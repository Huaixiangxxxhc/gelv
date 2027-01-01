import '../../spectra/regulated_verse_patterns.dart';
import '../../spectra/spectra_models.dart';
import 'rag_corpus.dart';
import 'rag_models.dart';

class MeterVerificationLine {
  const MeterVerificationLine({
    required this.index,
    required this.pattern,
    required this.text,
    required this.issues,
    this.rhyme,
  });

  final int index;
  final String pattern;
  final String text;
  final List<String> issues;
  final String? rhyme;

  Map<String, dynamic> toJson() => {
    'index': index,
    'pattern': pattern,
    'text': text,
    'issues': issues,
    if (rhyme != null) 'rhyme': rhyme,
  };
}

class MeterVerificationResult {
  const MeterVerificationResult({
    required this.genre,
    required this.title,
    required this.confidence,
    required this.lines,
    required this.issues,
    required this.rhymeChars,
    this.polyphoneNotes = const [],
    this.tuneName,
    this.variantId,
  });

  /// ci / shi / unknown
  final String genre;
  final String title;
  final double confidence;
  final List<MeterVerificationLine> lines;
  final List<String> issues;
  final List<String> rhymeChars;
  final List<String> polyphoneNotes;
  final String? tuneName;
  final String? variantId;

  int get lineCount => lines.length;

  int get charCount =>
      lines.fold<int>(0, (sum, line) => sum + line.text.length);

  String get summary {
    if (confidence <= 0) {
      return '未匹配到已知词谱或近体格律正格，以下按实际字音给出参考平仄对照。';
    }
    final percent = (confidence * 100).toStringAsFixed(0);
    final issueText = issues.isEmpty
        ? '平仄与韵位未发现明显问题'
        : '发现 ${issues.length} 处需复核问题';
    return '$title：逐字匹配度 $percent%，$issueText。';
  }

  Map<String, dynamic> toJson() => {
    'genre': genre,
    'title': title,
    'confidence': confidence,
    'matched': confidence > 0,
    'summary': summary,
    'tune_name': tuneName,
    'variant_id': variantId,
    'rhyme_chars': rhymeChars,
    'lines': [for (final line in lines) line.toJson()],
    'issues': issues,
    'polyphone_notes': polyphoneNotes,
  };
}

class MeterVerificationMatch {
  const MeterVerificationMatch({
    required this.genre,
    required this.title,
    required this.confidence,
    required this.patternLines,
    required this.tuneName,
    this.variantId,
  });

  final String genre;
  final String title;
  final double confidence;
  final List<String> patternLines;
  final String tuneName;
  final String? variantId;
}

/// 本地格律校验与逐字对照：先按句数/字数匹配词谱或近体格律正格，
/// 再依据平水韵表逐字核对“平/中/仄”与韵位。
class MeterVerifier {
  MeterVerifier(this.bundle) {
    _buildToneIndex();
  }

  final SpectraDataBundle bundle;
  final Map<String, Set<String>> _tonesByChar = {};
  final Map<String, List<RhymeGroupInfo>> _groupsByChar = {};
  final Set<String> _tuneNames = {};

  void _buildToneIndex() {
    for (final group in bundle.rhyme.groups) {
      final tone = group.tone == '入' ? '仄' : group.tone;
      for (final rune in group.chars.runes) {
        final ch = String.fromCharCode(rune);
        _tonesByChar.putIfAbsent(ch, () => <String>{}).add(tone);
        _groupsByChar.putIfAbsent(ch, () => <RhymeGroupInfo>[]).add(group);
      }
    }
    for (final tune in bundle.spectrum.tunes) {
      _tuneNames.add(tune.name);
      _tuneNames.addAll(tune.aliases.where((alias) => alias.isNotEmpty));
    }
  }

  static final RegExp _requestWords = RegExp(
    r'请|麻烦|帮我|帮忙|校对|校验|检测|检查|分析|看看|格律|平仄|押韵|韵脚|'
    r'词谱|词牌|是否|合律|出律|拗救|对仗|声律|韵律|问题|谢谢|请问|怎么|如何|为什么',
  );
  static String _cjkOnly(String value) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      if ((rune >= 0x3400 && rune <= 0x4DBF) ||
          (rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0xF900 && rune <= 0xFAFF) ||
          (rune >= 0x20000 && rune <= 0x2A6DF)) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  static List<String> extractLines(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final raw = normalized
        .split(RegExp(r'[\n，,。.！!？?；;、：:]'))
        .map(_cjkOnly)
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    return raw;
  }

  static bool _isRequestSegment(String segment) {
    return _requestWords.hasMatch(segment) &&
        (segment.length <= 12 ||
            RegExp(r'请|麻烦|帮我|帮忙|校对|校验|检测|检查|分析|谢谢|是否|怎么|如何').hasMatch(segment));
  }

  List<List<String>> _candidateLineSets(String input) {
    final base = extractLines(input);
    if (base.isEmpty) {
      return const [];
    }
    final candidates = <List<String>>[];
    void addCandidate(List<String> lines) {
      if (lines.isEmpty) {
        return;
      }
      final key = lines.join('|');
      if (candidates.any((item) => item.join('|') == key)) {
        return;
      }
      candidates.add(List<String>.unmodifiable(lines));
    }

    addCandidate(base);
    final filtered = base.where((line) => !_isRequestSegment(line)).toList();
    if (filtered.isNotEmpty) {
      addCandidate(filtered);
    }
    // 用户可能把题目、词牌、作者、朝代分行放在正文前；逐级去掉最多 3 个
    // 前置片段，再由评分器选择置信度最高的正文候选。
    for (var drop = 1; drop <= 3; drop++) {
      if (base.length > drop) {
        addCandidate(base.sublist(drop));
      }
      if (filtered.length > drop) {
        addCandidate(filtered.sublist(drop));
      }
    }
    // 处理“词牌名 + 正文”连写或首句带词牌名的情况。
    final sortedNames = _tuneNames.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final name in sortedNames) {
      for (final source in [base, filtered]) {
        if (source.isEmpty || source.first == name) {
          continue;
        }
        if (source.first.startsWith(name) &&
            source.first.length > name.length) {
          addCandidate([
            source.first.substring(name.length),
            ...source.skip(1),
          ]);
        }
      }
    }
    return candidates;
  }

  MeterVerificationResult verify(String input) {
    final candidates = _candidateLineSets(input);
    if (candidates.isEmpty) {
      return const MeterVerificationResult(
        genre: 'unknown',
        title: '未匹配已知词谱 / 近体格律',
        confidence: 0,
        lines: [],
        issues: ['未提取到可校验的诗句文本。'],
        rhymeChars: [],
      );
    }
    MeterVerificationResult? best;
    for (final lines in candidates) {
      final result = _verifyLines(lines);
      if (best == null ||
          result.confidence > best.confidence ||
          (result.confidence == best.confidence &&
              result.genre != 'unknown' &&
              best.genre == 'unknown')) {
        best = result;
      }
    }
    return best!;
  }

  MeterVerificationResult _verifyLines(List<String> lines) {
    final ci = _bestCiMatch(lines);
    final shi = _bestShiMatch(lines);
    MeterVerificationMatch? match;
    if (ci != null && shi != null) {
      match = ci.confidence >= shi.confidence ? ci : shi;
    } else {
      match = ci ?? shi;
    }
    if (match == null) {
      return _fallbackActualTones(lines);
    }
    final lineIssues = <String>[];
    final globalIssues = <String>[];
    final outputLines = <MeterVerificationLine>[];
    final rhymeChars = <String>[];
    final rhymeFootPositions = <String>{};
    final lineRhymes = <int, String>{};

    for (var i = 0; i < lines.length; i++) {
      final text = lines[i];
      final pattern = match.patternLines[i];
      final textRunes = text.runes.toList(growable: false);
      final patternRunes = pattern.runes.toList(growable: false);
      final issues = <String>[];
      for (var j = 0; j < textRunes.length && j < patternRunes.length; j++) {
        final ch = String.fromCharCode(textRunes[j]);
        final slot = String.fromCharCode(patternRunes[j]);
        if (slot == '中') {
          continue;
        }
        final tones = _tonesByChar[ch];
        if (tones == null || tones.isEmpty) {
          continue;
        }
        if (!tones.contains(slot)) {
          final actual = tones.length == 1 ? tones.first : tones.join('/');
          issues.add('第 ${i + 1} 句第 ${j + 1} 字“$ch”应为$slot声，实为$actual声');
        }
      }
      if (patternRunes.isNotEmpty &&
          String.fromCharCode(patternRunes.last) == '平') {
        final last = textRunes.isEmpty
            ? ''
            : String.fromCharCode(textRunes.last);
        if (last.isNotEmpty && !rhymeChars.contains(last)) {
          rhymeChars.add(last);
        }
        if (last.isNotEmpty) {
          rhymeFootPositions.add('$i:${textRunes.length - 1}');
          final groups = _groupsByChar[last] ?? const <RhymeGroupInfo>[];
          final rhymeNames = <String>[];
          for (final group in groups) {
            final display = _displayRhymeName(group.name);
            if (!rhymeNames.contains(display)) {
              rhymeNames.add(display);
            }
          }
          if (rhymeNames.isNotEmpty) {
            lineRhymes[i] = rhymeNames.join(' / ');
          }
        }
        final tones = last.isEmpty ? null : _tonesByChar[last];
        if (tones != null && tones.isNotEmpty && !tones.contains('平')) {
          issues.add('第 ${i + 1} 句韵脚“$last”宜押平声韵，实际读${tones.join('/')}声');
        }
      }
      if (issues.isNotEmpty) {
        lineIssues.addAll(issues);
      }
      outputLines.add(
        MeterVerificationLine(
          index: i + 1,
          pattern: pattern,
          text: text,
          issues: List.unmodifiable(issues),
          rhyme: lineRhymes[i],
        ),
      );
    }

    // 韵脚一致性：取可确定的平声韵部做交集比较（至少两个韵脚）。
    final rhymeGroupSets = <Set<String>>[];
    for (final ch in rhymeChars) {
      final groups =
          _groupsByChar[ch]
              ?.where((g) => g.tone == '平')
              .map((g) => g.name)
              .toSet() ??
          const <String>{};
      if (groups.isNotEmpty) {
        rhymeGroupSets.add(groups);
      }
    }
    if (rhymeGroupSets.length >= 2) {
      var shared = rhymeGroupSets.first;
      for (final set in rhymeGroupSets.skip(1)) {
        shared = shared.intersection(set);
      }
      if (shared.isEmpty) {
        globalIssues.add('韵脚“${rhymeChars.join('、')}”未落在同一平声韵部，请核对用韵。');
      }
    }
    globalIssues.addAll(lineIssues);

    return MeterVerificationResult(
      genre: match.genre,
      title: match.title,
      confidence: match.confidence,
      lines: List.unmodifiable(outputLines),
      issues: List.unmodifiable(globalIssues),
      rhymeChars: List.unmodifiable(rhymeChars),
      polyphoneNotes: List.unmodifiable(
        _collectPolyphoneNotes(lines, rhymeFootPositions),
      ),
      tuneName: match.tuneName,
      variantId: match.variantId,
    );
  }

  MeterVerificationResult _fallbackActualTones(List<String> lines) {
    final outputLines = <MeterVerificationLine>[];
    for (var i = 0; i < lines.length; i++) {
      final text = lines[i];
      final pattern = StringBuffer();
      for (final rune in text.runes) {
        final ch = String.fromCharCode(rune);
        final tones = _tonesByChar[ch];
        if (tones == null || tones.isEmpty || tones.length > 1) {
          pattern.write('中');
        } else {
          pattern.write(tones.first);
        }
      }
      outputLines.add(
        MeterVerificationLine(
          index: i + 1,
          pattern: pattern.toString(),
          text: text,
          issues: const [],
        ),
      );
    }
    return MeterVerificationResult(
      genre: 'unknown',
      title: '未匹配已知词谱 / 近体格律',
      confidence: 0,
      lines: List.unmodifiable(outputLines),
      issues: const ['未匹配到词牌或近体格律正格，以下按实际字音给出参考平仄对照；请补充词牌名或检查句读。'],
      rhymeChars: const [],
      polyphoneNotes: List.unmodifiable(
        _collectPolyphoneNotes(lines, const <String>{}),
      ),
    );
  }

  List<String> _collectPolyphoneNotes(
    List<String> lines,
    Set<String> rhymeFootPositions,
  ) {
    final notes = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final textRunes = lines[i].runes.toList(growable: false);
      for (var j = 0; j < textRunes.length; j++) {
        final ch = String.fromCharCode(textRunes[j]);
        final tones = _tonesByChar[ch];
        if (tones == null || !tones.contains('平') || !tones.contains('仄')) {
          continue;
        }
        final isFoot = rhymeFootPositions.contains('$i:$j');
        final groups = _groupsByChar[ch] ?? const <RhymeGroupInfo>[];
        final uniqueGroups = <RhymeGroupInfo>[];
        for (final group in groups) {
          if (!uniqueGroups.any((item) => item.name == group.name)) {
            uniqueGroups.add(group);
          }
        }
        final distinctRhymes = uniqueGroups.map((item) => item.name).toSet();
        if (isFoot && distinctRhymes.length > 1) {
          final details = uniqueGroups
              .map((group) {
                final toneLabel = group.tone == '平' ? '平声' : '仄声';
                return '$toneLabel（${_displayRhymeName(group.name)}）';
              })
              .join(' / ');
          notes.add('韵脚“$ch”（第 ${i + 1} 句第 ${j + 1} 字）是多音字，请自行核查：$details。');
        } else if (isFoot) {
          notes.add('韵脚“$ch”（第 ${i + 1} 句第 ${j + 1} 字）是多音字，请自行核查。');
        } else {
          notes.add('第 ${i + 1} 句第 ${j + 1} 字“$ch”是多音字，请自行核查。');
        }
      }
    }
    return notes;
  }

  String _displayRhymeName(String name) {
    if (name.startsWith('上平声·')) {
      return '上平${name.substring(4)}';
    }
    if (name.startsWith('下平声·')) {
      return '下平${name.substring(4)}';
    }
    return name.replaceFirst('·', '');
  }

  MeterVerificationMatch? _bestCiMatch(List<String> lines) {
    MeterVerificationMatch? best;
    for (final tune in bundle.spectrum.tunes) {
      for (final variant in tune.variants) {
        if (variant.lines.length != lines.length) {
          continue;
        }
        var structureOk = true;
        for (var i = 0; i < lines.length; i++) {
          if (variant.lines[i].slots.length != lines[i].length) {
            structureOk = false;
            break;
          }
        }
        if (!structureOk) {
          continue;
        }
        final patterns = [for (final line in variant.lines) line.pattern];
        final score = _scorePattern(lines, patterns);
        if (best == null ||
            score > best.confidence ||
            (score == best.confidence &&
                variant.isStandard &&
                best.variantId != null &&
                !best.variantId!.contains('.zhengti'))) {
          best = MeterVerificationMatch(
            genre: 'ci',
            title: '${tune.name}·${variant.name}',
            confidence: score,
            patternLines: patterns,
            tuneName: tune.name,
            variantId: variant.id,
          );
        }
      }
    }
    return best;
  }

  MeterVerificationMatch? _bestShiMatch(List<String> lines) {
    if (lines.length != 4 && lines.length != 8) {
      return null;
    }
    final length = lines.first.length;
    if (length != 5 && length != 7) {
      return null;
    }
    if (lines.any((line) => line.length != length)) {
      return null;
    }
    final verseLength = length == 5
        ? RegulatedVerseLength.five
        : RegulatedVerseLength.seven;
    final form = lines.length == 4
        ? RegulatedVerseForm.jueju
        : RegulatedVerseForm.lvshi;
    MeterVerificationMatch? best;
    for (final start in RegulatedVerseStart.values) {
      for (final rhyme in RegulatedVerseFirstLineRhyme.values) {
        final pattern = regulatedVersePattern(
          length: verseLength,
          form: form,
          start: start,
          firstLineRhyme: rhyme,
        );
        final score = _scorePattern(lines, pattern.lines);
        if (best == null || score > best.confidence) {
          best = MeterVerificationMatch(
            genre: 'shi',
            title: pattern.title,
            confidence: score,
            patternLines: pattern.lines,
            tuneName: pattern.title,
          );
        }
      }
    }
    return best;
  }

  double _scorePattern(List<String> lines, List<String> patterns) {
    var total = 0;
    var matched = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final textRunes = lines[i].runes.toList(growable: false);
      final patternRunes = patterns[i].runes.toList(growable: false);
      for (var j = 0; j < textRunes.length && j < patternRunes.length; j++) {
        total++;
        final ch = String.fromCharCode(textRunes[j]);
        final slot = String.fromCharCode(patternRunes[j]);
        if (slot == '中') {
          matched += 0.8;
          continue;
        }
        final tones = _tonesByChar[ch];
        if (tones == null || tones.isEmpty) {
          matched += 0.3;
        } else if (tones.contains(slot)) {
          matched += tones.length == 1 ? 1.0 : 0.9;
        }
      }
    }
    return total == 0 ? 0 : matched / total;
  }
}

class MeterIntent {
  const MeterIntent._();

  static final RegExp _explicitVerb = RegExp(
    r'校对|校验|检测|检查|判断.*(格律|平仄|押韵|合律)|是否合律|合律|出律|拗救',
  );
  static final RegExp _questionWords = RegExp(
    r'什么|怎么|如何|为什么|作者|是谁|出处|典故|来源|朝代|介绍|解释|意思|'
    r'怎么读|读音|拼音|句数|字数|韵部|吗|请问|释义|含义',
  );
  static final RegExp _interrogative = RegExp(
    r'多少|几(?:句|字|首|个)|哪些|哪一|哪个|是否|能否|可否',
  );
  static final RegExp _metadataLine = RegExp(
    r'(题目|标题|词牌|作者|朝代|体裁)\s*[:：]\s*[^\n，,。;；!?！？]+',
  );

  static bool isVerificationRequest(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      return false;
    }
    if (_explicitVerb.hasMatch(text)) {
      return true;
    }
    // “作者：王之涣 / 词牌：忆江南”是作品元数据，不是询问作者的问句。
    final intentText = text.replaceAll(_metadataLine, ' ');
    if (_questionWords.hasMatch(intentText) ||
        _interrogative.hasMatch(intentText)) {
      return false;
    }
    final lines = MeterVerifier.extractLines(text)
        .where((line) => !MeterVerifier._isRequestSegment(line))
        .toList(growable: false);
    return _looksLikePoemLines(lines);
  }

  static bool _looksLikePoemLines(List<String> lines) {
    if (lines.length < 2) {
      return false;
    }
    final substantial = lines.where((line) => line.length >= 4).length;
    if (substantial < 2) {
      return false;
    }
    if (lines.any((line) => line.length > 24)) {
      return false;
    }
    final totalChars = lines.fold<int>(0, (sum, line) => sum + line.length);
    return totalChars >= 10;
  }
}

List<RagDocument> selectVerificationEvidence(
  MeterVerificationResult verification,
  RagCorpus corpus,
) {
  final docs = <RagDocument>[];
  void addUnique(RagDocument? doc) {
    if (doc == null || docs.length >= 5) {
      return;
    }
    if (docs.any((item) => item.id == doc.id)) {
      return;
    }
    docs.add(doc);
  }

  if (verification.variantId != null) {
    for (final doc in corpus.documents) {
      if (doc.locator == 'variant:${verification.variantId}') {
        addUnique(doc);
        break;
      }
    }
  }
  for (final ch in verification.rhymeChars) {
    for (final doc in corpus.documents) {
      if (doc.kind == 'rhyme' && doc.text.contains(ch)) {
        addUnique(doc);
        if (docs.length >= 4) {
          break;
        }
      }
    }
    if (docs.length >= 4) {
      break;
    }
  }
  final fallbackQuery = verification.tuneName ?? '平水韵 格律 平仄';
  for (final hit in corpus.search(fallbackQuery, limit: 8)) {
    addUnique(hit.document);
    if (docs.length >= 5) {
      break;
    }
  }
  return docs;
}
