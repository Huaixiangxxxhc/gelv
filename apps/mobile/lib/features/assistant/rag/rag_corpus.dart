import 'dart:math' as math;
import 'dart:typed_data';

import '../../reference/reference_models.dart';
import '../../spectra/spectra_models.dart';
import 'rag_models.dart';

/// RAG 语料库：内置词谱（806 词牌/2241 谱式）+ 平水韵 106 部 + 在线拉取的诗词库/词典/典故。
///
/// 检索采用词法 n-gram 与本地语义向量混合打分（128 维特征哈希向量 + 领域概念特征）；
/// 在线来源文档标记为 `untrusted_external`，作为不可信外部证据展示。
class RagCorpus {
  RagCorpus(List<RagDocument> documents)
    : documents = List.unmodifiable(documents) {
    _entries = [
      for (final doc in this.documents)
        _Entry(doc, doc.searchable, doc.title.toLowerCase()),
    ];
  }

  final List<RagDocument> documents;
  late final List<_Entry> _entries;
  List<Float32List>? _vectors;
  List<double>? _vectorNorms;

  static const int _vectorDimension = 128;

  static const List<List<String>> _conceptGroups = [
    [
      '格律',
      '平仄',
      '平水韵',
      '押韵',
      '韵部',
      '韵脚',
      '词谱',
      '词牌',
      '近体诗',
      '绝句',
      '律诗',
      '对仗',
      '声律',
      '韵律',
      '读音',
      '发音',
      '声调',
      '音韵',
      '韵表',
      '用韵',
      '拗救',
      '粘对',
    ],
    ['典故', '典源', '出处', '用典', '成语', '故事', '人物', '地点'],
    ['释义', '意思', '含义', '词义', '解释', '词典', '字义', '字音', '拼音'],
    ['诗', '唐诗', '宋词', '古诗', '作者', '作品', '诗句', '朝代', '诗人'],
  ];

  Map<String, int> get kindCounts {
    final counts = <String, int>{};
    for (final doc in documents) {
      counts[doc.kind] = (counts[doc.kind] ?? 0) + 1;
    }
    return counts;
  }

  int countOf(Iterable<String> kinds) {
    var n = 0;
    for (final doc in documents) {
      if (kinds.contains(doc.kind)) {
        n++;
      }
    }
    return n;
  }

  /// 是否包含在线拉取的资料（诗词库 / 词典 / 通假字 / 典故）。
  bool get hasOnlineDocuments => documents.any((doc) => !doc.isBundled);

  List<RagHit> search(String query, {int limit = 8}) {
    final terms = _tokenize(query);
    if (terms.isEmpty) {
      return const [];
    }
    // 稀有词权重：让“看”这类只出现在少量韵部/作品中的字压过
    // “平水韵”这类几乎每篇都出现的通用词，避免语义分淹没有效命中。
    final idf = <String, double>{};
    for (final term in terms.keys) {
      var documentFrequency = 0;
      for (final entry in _entries) {
        if (entry.searchable.contains(term)) {
          documentFrequency++;
        }
      }
      idf[term] =
          math.log((_entries.length + 1) / (documentFrequency + 1)) + 1.0;
    }
    final lexical = List<double>.filled(_entries.length, 0);
    final lexicalHits = <int>[];
    var maxLexical = 0.0;
    for (var index = 0; index < _entries.length; index++) {
      final entry = _entries[index];
      var score = 0.0;
      for (final term in terms.entries) {
        final weighted = term.value * idf[term.key]!;
        if (entry.titleLower.contains(term.key)) {
          score += 3.0 * weighted;
        } else if (entry.searchable.contains(term.key)) {
          score += weighted;
        }
      }
      if (score > 0) {
        lexical[index] = score;
        lexicalHits.add(index);
        if (score > maxLexical) {
          maxLexical = score;
        }
      }
    }

    final queryVector = _embedQuery(terms, query);
    final queryNorm = _norm(queryVector);
    final scored = <RagHit>[];
    if (lexicalHits.length >= 3) {
      // 绝大多数查询已有词法命中：只对 Top 64 词法候选计算语义分，避免首问
      // 为 7,949 条文档全量构建 128 维向量（此前约 2.4 s）。
      final rankedLexical = [...lexicalHits]
        ..sort((a, b) {
          final byScore = lexical[b].compareTo(lexical[a]);
          return byScore != 0 ? byScore : a.compareTo(b);
        });
      final semanticScores = <int, double>{};
      if (queryNorm > 0) {
        final cachedVectors = _vectors;
        final cachedNorms = _vectorNorms;
        for (final index in rankedLexical.take(64)) {
          if (cachedVectors != null && cachedNorms != null) {
            semanticScores[index] = _cosine(
              queryVector,
              cachedVectors[index],
              queryNorm,
              cachedNorms[index],
            );
          } else {
            final vector = _embedDocument(_entries[index].document);
            semanticScores[index] = _cosine(
              queryVector,
              vector,
              queryNorm,
              _norm(vector),
            );
          }
        }
      }
      for (final index in lexicalHits) {
        final lexicalScore = lexical[index];
        final semanticScore = semanticScores[index] ?? 0.0;
        final normalizedLexical = maxLexical > 0
            ? lexicalScore / maxLexical
            : 0.0;
        final combined = normalizedLexical * 0.82 + semanticScore * 0.18;
        if (combined > 0.01) {
          scored.add(
            RagHit(
              _entries[index].document,
              combined,
              lexicalScore: lexicalScore,
              semanticScore: semanticScore,
            ),
          );
        }
      }
    } else {
      // 词法命中不足 3 条时走完整语义召回，保证无字面重合/长尾问题仍可用。
      final vectors = queryNorm > 0 ? _ensureVectors() : null;
      final norms = _vectorNorms;
      for (var index = 0; index < _entries.length; index++) {
        final lexicalScore = lexical[index];
        final semanticScore = queryNorm > 0 && vectors != null && norms != null
            ? _cosine(queryVector, vectors[index], queryNorm, norms[index])
            : 0.0;
        if (lexicalScore <= 0 && semanticScore <= 0.02) {
          continue;
        }
        final normalizedLexical = maxLexical > 0
            ? lexicalScore / maxLexical
            : 0.0;
        final combined = lexicalScore > 0
            ? normalizedLexical * 0.82 + semanticScore * 0.18
            : semanticScore * 0.45;
        if (combined > 0.01) {
          scored.add(
            RagHit(
              _entries[index].document,
              combined,
              lexicalScore: lexicalScore,
              semanticScore: semanticScore,
            ),
          );
        }
      }
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      return a.document.id.compareTo(b.document.id);
    });
    return scored.take(limit).toList(growable: false);
  }

  List<Float32List> _ensureVectors() {
    final cached = _vectors;
    if (cached != null) {
      return cached;
    }
    final vectors = List<Float32List>.generate(
      _entries.length,
      (index) => _embedDocument(_entries[index].document),
      growable: false,
    );
    final norms = List<double>.generate(
      vectors.length,
      (index) => _norm(vectors[index]),
      growable: false,
    );
    _vectors = vectors;
    _vectorNorms = norms;
    return vectors;
  }

  Float32List _embedDocument(RagDocument doc) {
    final vector = Float32List(_vectorDimension);
    final title = doc.title.toLowerCase();
    final text = doc.text.toLowerCase();
    _addTextFeatures(vector, title, unigramWeight: 1.5, bigramWeight: 3.0);
    final truncated = _truncateRunes(text, 260);
    _addTextFeatures(vector, truncated, unigramWeight: 0.7, bigramWeight: 1.4);
    _addFeature(vector, 'kind:${doc.kind}', 2.5);
    _addConceptFeatures(vector, '$title $text');
    return vector;
  }

  Float32List _embedQuery(Map<String, double> terms, String query) {
    final vector = Float32List(_vectorDimension);
    for (final term in terms.entries) {
      final length = term.key.runes.length;
      final isAscii = term.key.codeUnits.every((code) => code < 128);
      final prefix = isAscii && length >= 2
          ? 'w:'
          : length >= 2
          ? 'b:'
          : 'u:';
      _addFeature(vector, '$prefix${term.key}', term.value * 1.4);
    }
    _addConceptFeatures(vector, query.toLowerCase());
    return vector;
  }

  void _addTextFeatures(
    Float32List vector,
    String text, {
    required double unigramWeight,
    required double bigramWeight,
  }) {
    final cjk = StringBuffer();
    final ascii = StringBuffer();

    void flushCjk() {
      final raw = cjk.toString();
      if (raw.isEmpty) {
        return;
      }
      final runes = raw.runes.toList(growable: false);
      for (final rune in runes) {
        _addFeature(vector, 'u:${String.fromCharCode(rune)}', unigramWeight);
      }
      for (var i = 0; i + 1 < runes.length; i++) {
        final bigram =
            String.fromCharCode(runes[i]) + String.fromCharCode(runes[i + 1]);
        _addFeature(vector, 'b:$bigram', bigramWeight);
      }
      cjk.clear();
    }

    void flushAscii() {
      final word = ascii.toString().trim();
      if (word.length >= 2) {
        _addFeature(vector, 'w:$word', unigramWeight * 1.5);
      }
      ascii.clear();
    }

    for (final rune in text.runes) {
      if (_isCjk(rune)) {
        flushAscii();
        cjk.writeCharCode(rune);
      } else if ((rune >= 0x30 && rune <= 0x39) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        flushCjk();
        ascii.writeCharCode(rune);
      } else {
        flushCjk();
        flushAscii();
      }
    }
    flushCjk();
    flushAscii();
  }

  void _addConceptFeatures(Float32List vector, String text) {
    for (var index = 0; index < _conceptGroups.length; index++) {
      final group = _conceptGroups[index];
      if (group.any(text.contains)) {
        _addFeature(vector, 'concept:$index', 3.0);
      }
    }
  }

  void _addFeature(Float32List vector, String feature, double weight) {
    final hash = _fnv1a(feature);
    final index = hash % _vectorDimension;
    final sign = (_fnv1a('s:$feature') & 1) == 0 ? 1.0 : -1.0;
    vector[index] += sign * weight;
  }

  static int _fnv1a(String value) {
    var hash = 0x811c9dc5;
    for (final code in value.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  static double _norm(Float32List vector) {
    var sum = 0.0;
    for (final value in vector) {
      sum += value * value;
    }
    return sum == 0 ? 0 : math.sqrt(sum);
  }

  static double _cosine(
    Float32List a,
    Float32List b,
    double normA,
    double normB,
  ) {
    if (normA == 0 || normB == 0) {
      return 0;
    }
    var dot = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
    }
    return (dot / (normA * normB)).clamp(0.0, 1.0);
  }

  static String _truncateRunes(String value, int maxRunes) {
    final runes = value.runes;
    if (runes.length <= maxRunes) {
      return value;
    }
    return String.fromCharCodes(runes.take(maxRunes));
  }

  static bool _isCjk(int rune) =>
      (rune >= 0x3400 && rune <= 0x4DBF) ||
      (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0x20000 && rune <= 0x2A6DF);

  static const Set<String> _stopUnigrams = {
    '的',
    '了',
    '吗',
    '呢',
    '是',
    '在',
    '请',
    '问',
    '什',
    '么',
    '哪',
    '个',
    '些',
    '怎',
    '如',
    '何',
    '介',
    '绍',
    '说',
    '明',
    '告',
    '诉',
    '一',
    '下',
    '和',
    '与',
    '及',
    '属',
    '于',
    '为',
    '有',
    '我',
    '你',
    '吧',
    '啊',
    '把',
    '被',
    '这',
    '那',
  };
  static const Set<String> _stopBigrams = {
    '什么',
    '哪个',
    '哪些',
    '怎么',
    '如何',
    '介绍',
    '说明',
    '告诉',
    '一下',
    '是否',
    '可以',
    '请问',
    '相关',
    '关于',
  };
  static const Set<String> _stopAscii = {
    'the',
    'and',
    'for',
    'with',
    'what',
    'is',
  };

  static Map<String, double> _tokenize(String query) {
    final terms = <String, double>{};
    final text = query.toLowerCase();
    final cjk = StringBuffer();
    final ascii = StringBuffer();

    void flushCjk() {
      final raw = cjk.toString();
      if (raw.isEmpty) {
        return;
      }
      final runes = raw.runes.toList(growable: false);
      for (final rune in runes) {
        final single = String.fromCharCode(rune);
        if (!_stopUnigrams.contains(single)) {
          terms[single] = 0.6;
        }
      }
      for (var i = 0; i + 1 < runes.length; i++) {
        final bigram =
            String.fromCharCode(runes[i]) + String.fromCharCode(runes[i + 1]);
        if (!_stopBigrams.contains(bigram)) {
          terms[bigram] = 2.0;
        }
      }
      cjk.clear();
    }

    void flushAscii() {
      final word = ascii.toString().trim();
      if (word.length >= 2 && !_stopAscii.contains(word)) {
        terms[word] = 1.5;
      }
      ascii.clear();
    }

    for (final rune in text.runes) {
      if (_isCjk(rune)) {
        flushAscii();
        cjk.writeCharCode(rune);
      } else if ((rune >= 0x30 && rune <= 0x39) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        flushCjk();
        ascii.writeCharCode(rune);
      } else {
        flushCjk();
        flushAscii();
      }
    }
    flushCjk();
    flushAscii();
    return terms;
  }

  static RagCorpus fromSources({
    required SpectraDataBundle spectra,
    ReferenceIndexData? reference,
  }) {
    final docs = <RagDocument>[];

    // 1) 内置词谱：806 词牌 / 2241 谱式
    final book = spectra.spectrum.book;
    for (final tune in spectra.spectrum.tunes) {
      for (final variant in tune.variants) {
        final patterns = variant.lines.map((line) => line.pattern).join(' / ');
        final rhymeGroups = variant.lines
            .where((line) => line.rhyme != null)
            .map((line) => '${line.rhyme!.type}（${line.rhyme!.group}）')
            .toSet()
            .join('、');
        docs.add(
          RagDocument(
            id: 'spectrum:${variant.id}',
            kind: 'spectrum',
            title: '${tune.name}·${variant.name}',
            text:
                '词牌：${tune.name}'
                '${tune.aliases.isNotEmpty ? '（别名：${tune.aliases.join('、')}）' : ''}；'
                '格体：${variant.name}${variant.isStandard ? '（正体）' : ''}；'
                '分类：${tune.category}；句数：${variant.lineCount}；字数：${variant.charCount}；'
                '韵情：${variant.rhymeType}'
                '${rhymeGroups.isNotEmpty ? '；韵位：$rhymeGroups' : ''}；'
                '逐句句式：$patterns；谱书：${book.name}；'
                '来源：${variant.sourceIds.join('、')}',
            sourceId: book.sourceId.isEmpty
                ? 'chinese_poetry_analyzer'
                : book.sourceId,
            version: 'spectrum-bundled',
            license: book.license.isEmpty ? 'MIT（README 声明）' : book.license,
            locator: 'variant:${variant.id}',
            trust: 'internal_bundled',
            trustLevel: 'verified',
            untrusted: false,
          ),
        );
      }
    }

    // 2) 内置韵表：平水韵 106 部
    for (final group in spectra.rhyme.groups) {
      docs.add(
        RagDocument(
          id: 'rhyme:${group.order}',
          kind: 'rhyme',
          title: '平水韵·${group.name}',
          text:
              '韵书：${spectra.rhyme.system.name}；韵部：${group.name}；声调：${group.tone}；'
              '收字 ${group.chars.length} 个：${group.chars}',
          sourceId: 'ping_shui_106',
          version: spectra.rhyme.system.version,
          license: '韵表数据（内置）',
          locator: 'group:${group.order}',
          trust: 'internal_bundled',
          trustLevel: 'verified',
          untrusted: false,
        ),
      );
    }

    // 3) 在线拉取：诗词库 / 词典 / 通假字 / 典故（外部数据，仅作参考证据）
    if (reference != null) {
      for (final work in reference.poetryWorks) {
        if (work.versions.isEmpty) {
          continue;
        }
        final v = work.versions.first;
        docs.add(
          RagDocument(
            id: 'poetry:${work.workId}',
            kind: 'poetry',
            title: '《${work.title}》${work.author}',
            author: work.author,
            text:
                '作品：${work.title}；作者：${work.author}；朝代：${work.dynasty}；体裁：${work.genre}；'
                '正文：${v.text}；来源：${v.sourceId}；版本：${v.version}；许可：${v.license}',
            sourceId: v.sourceId,
            version: v.version,
            license: v.license,
            locator: 'work:${work.workId}',
            trust: 'untrusted_external',
            trustLevel: 'untrusted',
            untrusted: true,
          ),
        );
      }
      for (final record in reference.lexiconRecords) {
        docs.add(
          RagDocument(
            id: 'lexicon:${record.id}',
            kind: 'lexicon',
            title: '词典·${record.headword}',
            text:
                '词头：${record.headword}'
                '${record.aliases.isNotEmpty ? '（别名/异体：${record.aliases.join('、')}）' : ''}；'
                '类型：${record.recordType}'
                '${record.reading != null ? '；读音：${record.reading}' : ''}'
                '${record.pos.isNotEmpty ? '；词性：${record.pos.join('、')}' : ''}；'
                '释义：${record.definition ?? record.meaningText}；原文/书证：${record.text}；'
                '审核：${record.reviewStatus}；来源：${record.sourceId}；许可：${record.license}',
            sourceId: record.sourceId,
            version: record.version,
            license: record.license,
            locator: 'lexicon:${record.id}',
            trust: 'untrusted_external',
            trustLevel: 'untrusted',
            untrusted: true,
          ),
        );
      }
      for (final record in reference.tongjiaziRecords) {
        docs.add(
          RagDocument(
            id: 'tongjiazi:${record.id}',
            kind: 'tongjiazi',
            title: '通假字·${record.headword}',
            text:
                '通假字：${record.headword}；释义：${record.definition ?? record.meaningText}；'
                '书证：${record.text}；审核：${record.reviewStatus}；来源：${record.sourceId}；许可：${record.license}',
            sourceId: record.sourceId,
            version: record.version,
            license: record.license,
            locator: 'tongjiazi:${record.id}',
            trust: 'untrusted_external',
            trustLevel: 'untrusted',
            untrusted: true,
          ),
        );
      }
      for (final record in reference.allusionRecords) {
        docs.add(
          RagDocument(
            id: 'allusion:${record.id}',
            kind: 'allusion',
            title: '典故·${record.headword}',
            text:
                '典故：${record.headword}'
                '${record.aliases.isNotEmpty ? '（${record.aliases.join('、')}）' : ''}；'
                '典实：${record.allusionFact}；释义：${record.definition}；书证：${record.text}'
                '${record.persons.isNotEmpty ? '；人物：${record.persons.join('、')}' : ''}'
                '${record.places.isNotEmpty ? '；地点：${record.places.join('、')}' : ''}；'
                '审核：${record.reviewStatus}；来源：${record.sourceId}；许可：${record.license}',
            sourceId: record.sourceId,
            version: record.version,
            license: record.license,
            locator: 'allusion:${record.id}',
            trust: 'untrusted_external',
            trustLevel: 'untrusted',
            untrusted: true,
          ),
        );
      }
    }
    return RagCorpus(docs);
  }
}

class _Entry {
  const _Entry(this.document, this.searchable, this.titleLower);

  final RagDocument document;
  final String searchable;
  final String titleLower;
}
