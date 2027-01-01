class SpectraDatasetVersion {
  const SpectraDatasetVersion({
    required this.id,
    required this.version,
    this.schemaVersion,
  });

  factory SpectraDatasetVersion.fromJson(Map<String, dynamic> json) {
    return SpectraDatasetVersion(
      id: _requireString(json, 'id'),
      version: _requireString(json, 'version'),
      schemaVersion: _optionalString(json, 'schema_version'),
    );
  }

  final String id;
  final String version;
  final String? schemaVersion;
}

class SpectrumDataset {
  const SpectrumDataset({
    required this.schemaVersion,
    required this.book,
    required this.genre,
    required this.tunes,
  });

  factory SpectrumDataset.fromJson(Map<String, dynamic> json) {
    return SpectrumDataset(
      schemaVersion: _requireString(json, 'schema_version'),
      book: SpectrumBook.fromJson(_requireMap(json['book'], 'book')),
      genre: _requireString(json, 'genre'),
      tunes: _parseObjectList(json['tunes'], 'tunes', SpectrumTune.fromJson),
    );
  }

  final String schemaVersion;
  final SpectrumBook book;
  final String genre;
  final List<SpectrumTune> tunes;
}

class SpectrumBook {
  const SpectrumBook({
    required this.id,
    required this.name,
    required this.dynasty,
    required this.year,
    required this.edition,
    required this.sourceId,
    required this.license,
  });

  factory SpectrumBook.fromJson(Map<String, dynamic> json) {
    return SpectrumBook(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      dynasty: _requireString(json, 'dynasty'),
      year: _requireInt(json, 'year'),
      edition: _requireString(json, 'edition'),
      sourceId: _requireString(json, 'source_id'),
      license: _requireString(json, 'license'),
    );
  }

  final String id;
  final String name;
  final String dynasty;
  final int year;
  final String edition;
  final String sourceId;
  final String license;
}

class SpectrumTune {
  const SpectrumTune({
    required this.id,
    required this.name,
    required this.aliases,
    required this.category,
    required this.variants,
  });

  factory SpectrumTune.fromJson(Map<String, dynamic> json) {
    return SpectrumTune(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      aliases: _stringList(json['aliases'], 'aliases'),
      category: _requireString(json, 'category'),
      variants: _parseObjectList(
        json['variants'],
        'variants',
        SpectrumVariant.fromJson,
      ),
    );
  }

  final String id;
  final String name;
  final List<String> aliases;
  final String category;
  final List<SpectrumVariant> variants;

  bool matchesQuery(String query) {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      return true;
    }
    return name.contains(normalized) ||
        aliases.any((alias) => alias.contains(normalized));
  }
}

class SpectrumVariant {
  const SpectrumVariant({
    required this.id,
    required this.name,
    required this.isStandard,
    required this.sections,
    required this.lineCount,
    required this.charCount,
    required this.rhymeType,
    required this.lines,
    required this.sourceIds,
    required this.exampleWorks,
    this.notes,
  });

  factory SpectrumVariant.fromJson(Map<String, dynamic> json) {
    return SpectrumVariant(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      isStandard: _requireBool(json, 'is_standard'),
      sections: _requireInt(json, 'sections'),
      lineCount: _requireInt(json, 'line_count'),
      charCount: _requireInt(json, 'char_count'),
      rhymeType: _requireString(json, 'rhyme_type'),
      lines: _parseObjectList(json['lines'], 'lines', SpectrumLine.fromJson),
      sourceIds: _stringList(json['source_ids'], 'source_ids'),
      exampleWorks: _optionalStringList(json['example_works'], 'example_works'),
      notes: _optionalString(json, 'notes'),
    );
  }

  final String id;
  final String name;
  final bool isStandard;
  final int sections;
  final int lineCount;
  final int charCount;
  final String rhymeType;
  final List<SpectrumLine> lines;
  final List<String> sourceIds;
  final List<String> exampleWorks;
  final String? notes;
}

class SpectrumLine {
  const SpectrumLine({
    required this.index,
    required this.section,
    required this.pattern,
    required this.slots,
    this.rhyme,
  });

  factory SpectrumLine.fromJson(Map<String, dynamic> json) {
    final rhymeJson = _optionalMap(json['rhyme'], 'rhyme');
    return SpectrumLine(
      index: _requireInt(json, 'index'),
      section: _requireInt(json, 'section'),
      pattern: _requireString(json, 'pattern'),
      slots: _stringList(json['slots'], 'slots'),
      rhyme: rhymeJson == null
          ? null
          : SpectrumRhymeConstraint.fromJson(rhymeJson),
    );
  }

  final int index;
  final int section;
  final String pattern;
  final List<String> slots;
  final SpectrumRhymeConstraint? rhyme;
}

class SpectrumRhymeConstraint {
  const SpectrumRhymeConstraint({
    required this.type,
    required this.system,
    required this.group,
    required this.positions,
  });

  factory SpectrumRhymeConstraint.fromJson(Map<String, dynamic> json) {
    return SpectrumRhymeConstraint(
      type: _requireString(json, 'type'),
      system: _requireString(json, 'system'),
      group: _requireString(json, 'group'),
      positions: _optionalIntList(json['positions'], 'positions'),
    );
  }

  final String type;
  final String system;
  final String group;
  final List<int> positions;
}

class RhymeDataset {
  const RhymeDataset({
    required this.schemaVersion,
    required this.system,
    required this.groups,
  });

  factory RhymeDataset.fromJson(Map<String, dynamic> json) {
    return RhymeDataset(
      schemaVersion: _requireString(json, 'schema_version'),
      system: RhymeSystemInfo.fromJson(
        _requireMap(json['rhyme_system'], 'rhyme_system'),
      ),
      groups: _parseObjectList(
        json['groups'],
        'groups',
        RhymeGroupInfo.fromJson,
      ),
    );
  }

  final String schemaVersion;
  final RhymeSystemInfo system;
  final List<RhymeGroupInfo> groups;
}

class RhymeSystemInfo {
  const RhymeSystemInfo({
    required this.id,
    required this.name,
    required this.version,
  });

  factory RhymeSystemInfo.fromJson(Map<String, dynamic> json) {
    return RhymeSystemInfo(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      version: _requireString(json, 'version'),
    );
  }

  final String id;
  final String name;
  final String version;
}

class RhymeGroupInfo {
  const RhymeGroupInfo({
    required this.name,
    required this.tone,
    required this.order,
    required this.chars,
  });

  factory RhymeGroupInfo.fromJson(Map<String, dynamic> json) {
    return RhymeGroupInfo(
      name: _requireString(json, 'name'),
      tone: _requireString(json, 'tone'),
      order: _requireInt(json, 'order'),
      chars: _requireString(json, 'chars'),
    );
  }

  final String name;
  final String tone;
  final int order;
  final String chars;

  List<String> get characterList {
    return chars.runes.map(String.fromCharCode).toList(growable: false);
  }

  bool containsCharacter(String value) {
    final runes = value.runes;
    if (runes.isEmpty) {
      return false;
    }
    return chars.contains(String.fromCharCode(runes.first));
  }
}

class ReverseSampleDataset {
  const ReverseSampleDataset({
    required this.schemaVersion,
    required this.datasetVersion,
    required this.samples,
  });

  factory ReverseSampleDataset.fromJson(Map<String, dynamic> json) {
    return ReverseSampleDataset(
      schemaVersion: _requireString(json, 'schema_version'),
      datasetVersion: SpectraDatasetVersion.fromJson(
        _requireMap(json['dataset_version'], 'dataset_version'),
      ),
      samples: _parseObjectList(
        json['samples'],
        'samples',
        ReverseMatchSample.fromJson,
      ),
    );
  }

  final String schemaVersion;
  final SpectraDatasetVersion datasetVersion;
  final List<ReverseMatchSample> samples;
}

class ReverseMatchSample {
  const ReverseMatchSample({
    required this.id,
    required this.label,
    required this.inputText,
    required this.isFragment,
    required this.result,
  });

  factory ReverseMatchSample.fromJson(Map<String, dynamic> json) {
    return ReverseMatchSample(
      id: _requireString(json, 'id'),
      label: _requireString(json, 'label'),
      inputText: _requireString(json, 'input_text'),
      isFragment: _requireBool(json, 'is_fragment'),
      result: ReverseMatchResultData.fromJson(
        _requireMap(json['result'], 'result'),
      ),
    );
  }

  final String id;
  final String label;
  final String inputText;
  final bool isFragment;
  final ReverseMatchResultData result;
}

class ReverseMatchResultData {
  const ReverseMatchResultData({
    required this.schemaVersion,
    required this.inputLines,
    required this.candidates,
    required this.datasetVersion,
  });

  factory ReverseMatchResultData.fromJson(Map<String, dynamic> json) {
    final candidates =
        _parseObjectList(
            json['candidates'],
            'candidates',
            ReverseMatchCandidate.fromJson,
          ).toList(growable: false)
          ..sort((left, right) => right.score.compareTo(left.score));
    return ReverseMatchResultData(
      schemaVersion: _requireString(json, 'schema_version'),
      inputLines: _stringList(json['input_lines'], 'input_lines'),
      candidates: candidates,
      datasetVersion: SpectraDatasetVersion.fromJson(
        _requireMap(json['dataset_version'], 'dataset_version'),
      ),
    );
  }

  final String schemaVersion;
  final List<String> inputLines;
  final List<ReverseMatchCandidate> candidates;
  final SpectraDatasetVersion datasetVersion;
}

class ReverseMatchCandidate {
  const ReverseMatchCandidate({
    required this.tuneId,
    required this.tuneName,
    required this.variantId,
    required this.variantName,
    required this.score,
    required this.matchedLines,
    required this.totalInputLines,
    required this.toneMatches,
    required this.toneTotal,
    required this.rhymeConsistent,
    required this.conflicts,
    required this.notes,
  });

  factory ReverseMatchCandidate.fromJson(Map<String, dynamic> json) {
    return ReverseMatchCandidate(
      tuneId: _requireString(json, 'tune_id'),
      tuneName: _requireString(json, 'tune_name'),
      variantId: _requireString(json, 'variant_id'),
      variantName: _requireString(json, 'variant_name'),
      score: _requireDouble(json, 'score'),
      matchedLines: _requireInt(json, 'matched_lines'),
      totalInputLines: _requireInt(json, 'total_input_lines'),
      toneMatches: _requireInt(json, 'tone_matches'),
      toneTotal: _requireInt(json, 'tone_total'),
      rhymeConsistent: _optionalBoolValue(json['rhyme_consistent']),
      conflicts: _optionalStringList(json['conflicts'], 'conflicts'),
      notes: _optionalStringList(json['notes'], 'notes'),
    );
  }

  final String tuneId;
  final String tuneName;
  final String variantId;
  final String variantName;
  final double score;
  final int matchedLines;
  final int totalInputLines;
  final int toneMatches;
  final int toneTotal;
  final bool? rhymeConsistent;
  final List<String> conflicts;
  final List<String> notes;

  String get rhymeConsistencyLabel {
    if (rhymeConsistent == true) {
      return '一致';
    }
    if (rhymeConsistent == false) {
      return '不一致';
    }
    return '证据不足';
  }

  double get toneMatchRate => toneTotal == 0 ? 0 : toneMatches / toneTotal;
}

class ScriptMappingDataset {
  ScriptMappingDataset({
    required this.id,
    required this.name,
    required this.version,
    required this.disclaimer,
    required this.source,
    required this.s2tChars,
    required this.s2tPhrases,
    required this.t2sChars,
    required this.t2sPhrases,
  });

  factory ScriptMappingDataset.fromJson(Map<String, dynamic> json) {
    final s2t = _optionalMap(json['s2t'], 's2t');
    if (s2t != null) {
      final t2s = _requireMap(json['t2s'], 't2s');
      return ScriptMappingDataset(
        id: _requireString(json, 'id'),
        name: _requireString(json, 'name'),
        version: _requireString(json, 'version'),
        disclaimer: _requireString(json, 'disclaimer'),
        source: ScriptMappingSource.fromJson(
          _requireMap(json['source'], 'source'),
        ),
        s2tChars: _stringMap(s2t['chars'], 's2t.chars'),
        s2tPhrases: _stringMap(s2t['phrases'], 's2t.phrases'),
        t2sChars: _stringMap(t2s['chars'], 't2s.chars'),
        t2sPhrases: _stringMap(t2s['phrases'], 't2s.phrases'),
      );
    }
    // 兼容旧版 28 组 rules 夹具（仅作为测试数据兜底，不再用于生产包）。
    final rules = _parseObjectList(
      json['rules'],
      'rules',
      ScriptMappingRule.fromJson,
    );
    final s2tChars = <String, String>{};
    final t2sChars = <String, String>{};
    for (final rule in rules) {
      s2tChars.putIfAbsent(rule.from, () => rule.to);
      t2sChars.putIfAbsent(rule.to, () => rule.from);
    }
    return ScriptMappingDataset(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      version: _requireString(json, 'version'),
      disclaimer: _requireString(json, 'disclaimer'),
      source: ScriptMappingSource.fromJson(
        _requireMap(json['source'], 'source'),
      ),
      s2tChars: s2tChars,
      s2tPhrases: const {},
      t2sChars: t2sChars,
      t2sPhrases: const {},
    );
  }

  final String id;
  final String name;
  final String version;
  final String disclaimer;
  final ScriptMappingSource source;
  final Map<String, String> s2tChars;
  final Map<String, String> s2tPhrases;
  final Map<String, String> t2sChars;
  final Map<String, String> t2sPhrases;

  int get ruleCount =>
      s2tChars.length + s2tPhrases.length + t2sChars.length + t2sPhrases.length;

  late final int _s2tMaxPhraseLength = _maxPhraseLength(s2tPhrases);
  late final int _t2sMaxPhraseLength = _maxPhraseLength(t2sPhrases);

  static int _maxPhraseLength(Map<String, String> phrases) {
    var max = 0;
    for (final key in phrases.keys) {
      final length = key.runes.length;
      if (length > max) {
        max = length;
      }
    }
    return max;
  }

  ScriptConversionResult convert(String input, ScriptDirection direction) {
    final isS2t = direction == ScriptDirection.simplifiedToTraditional;
    final charMap = isS2t ? s2tChars : t2sChars;
    final phraseMap = isS2t ? s2tPhrases : t2sPhrases;
    final maxPhraseLength = isS2t ? _s2tMaxPhraseLength : _t2sMaxPhraseLength;
    final inputRunes = input.runes.toList(growable: false);
    final segments = <ScriptCharConversion>[];
    final output = StringBuffer();
    var position = 0;
    while (position < inputRunes.length) {
      String? phraseFrom;
      String? phraseTo;
      if (maxPhraseLength >= 2) {
        final remaining = inputRunes.length - position;
        final upper = remaining < maxPhraseLength ? remaining : maxPhraseLength;
        for (var length = upper; length >= 2; length--) {
          final candidate = String.fromCharCodes(
            inputRunes.sublist(position, position + length),
          );
          final target = phraseMap[candidate];
          if (target != null) {
            phraseFrom = candidate;
            phraseTo = target;
            break;
          }
        }
      }
      if (phraseFrom != null && phraseTo != null) {
        final changed = phraseFrom != phraseTo;
        output.write(phraseTo);
        segments.add(
          ScriptCharConversion(
            index: position,
            original: phraseFrom,
            converted: phraseTo,
            rule: changed
                ? ScriptMappingRule(
                    from: phraseFrom,
                    to: phraseTo,
                    kind: 'phrase',
                    note: 'OpenCC 词组映射',
                  )
                : null,
          ),
        );
        position += phraseFrom.runes.length;
        continue;
      }
      final original = String.fromCharCode(inputRunes[position]);
      final converted = charMap[original] ?? original;
      output.write(converted);
      segments.add(
        ScriptCharConversion(
          index: position,
          original: original,
          converted: converted,
          rule: converted == original
              ? null
              : ScriptMappingRule(
                  from: original,
                  to: converted,
                  kind: 'char',
                  note: 'OpenCC 字符映射',
                ),
        ),
      );
      position += 1;
    }
    return ScriptConversionResult(
      input: input,
      output: output.toString(),
      direction: direction,
      chars: List.unmodifiable(segments),
      dataset: this,
    );
  }
}

class SpectraDataBundle {
  const SpectraDataBundle({
    required this.spectrum,
    required this.rhyme,
    required this.reverseSamples,
    required this.scriptMapping,
  });

  final SpectrumDataset spectrum;
  final RhymeDataset rhyme;
  final ReverseSampleDataset reverseSamples;
  final ScriptMappingDataset scriptMapping;

  ReverseMatchSample? findReverseSample(String input) {
    final target = _normalizeReverseText(input);
    for (final sample in reverseSamples.samples) {
      if (_normalizeReverseText(sample.inputText) == target) {
        return sample;
      }
    }
    return null;
  }

  ScriptConversionResult convertScript(
    String input,
    ScriptDirection direction,
  ) {
    return scriptMapping.convert(input, direction);
  }
}

class ScriptMappingSource {
  const ScriptMappingSource({
    required this.sourceId,
    required this.title,
    required this.version,
    required this.license,
    this.url,
    this.sha256 = const {},
  });

  factory ScriptMappingSource.fromJson(Map<String, dynamic> json) {
    return ScriptMappingSource(
      sourceId: _requireString(json, 'source_id'),
      title: _requireString(json, 'title'),
      version: _requireString(json, 'version'),
      license: _requireString(json, 'license'),
      url: _optionalString(json, 'url'),
      sha256: _optionalStringMap(json['sha256'], 'sha256'),
    );
  }

  final String sourceId;
  final String title;
  final String version;
  final String license;
  final String? url;
  final Map<String, String> sha256;
}

class ScriptMappingRule {
  const ScriptMappingRule({
    required this.from,
    required this.to,
    required this.kind,
    required this.note,
  });

  factory ScriptMappingRule.fromJson(Map<String, dynamic> json) {
    return ScriptMappingRule(
      from: _requireString(json, 'from'),
      to: _requireString(json, 'to'),
      kind: _requireString(json, 'kind'),
      note: _requireString(json, 'note'),
    );
  }

  final String from;
  final String to;
  final String kind;
  final String note;
}

enum ScriptDirection {
  simplifiedToTraditional('简 → 繁'),
  traditionalToSimplified('繁 → 简');

  const ScriptDirection(this.label);

  final String label;
}

class ScriptConversionResult {
  const ScriptConversionResult({
    required this.input,
    required this.output,
    required this.direction,
    required this.chars,
    required this.dataset,
  });

  final String input;
  final String output;
  final ScriptDirection direction;
  final List<ScriptCharConversion> chars;
  final ScriptMappingDataset dataset;

  List<ScriptCharConversion> get differences {
    return chars.where((item) => item.changed).toList(growable: false);
  }
}

class ScriptCharConversion {
  const ScriptCharConversion({
    required this.index,
    required this.original,
    required this.converted,
    required this.rule,
  });

  final int index;
  final String original;
  final String converted;
  final ScriptMappingRule? rule;

  bool get changed => original != converted;
}

Map<String, dynamic> _requireMap(Object? value, String field) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw FormatException('$field 必须是对象');
}

Map<String, dynamic>? _optionalMap(Object? value, String field) {
  if (value == null) {
    return null;
  }
  return _requireMap(value, field);
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) {
    return value;
  }
  throw FormatException('$key 缺失或不是字符串');
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw FormatException('$key 必须是字符串');
}

Map<String, String> _stringMap(Object? value, String field) {
  final map = _requireMap(value, field);
  final out = <String, String>{};
  for (final entry in map.entries) {
    if (entry.value is! String) {
      throw FormatException('$field.${entry.key} 必须是字符串');
    }
    out[entry.key] = entry.value as String;
  }
  return Map<String, String>.unmodifiable(out);
}

Map<String, String> _optionalStringMap(Object? value, String field) {
  if (value == null) {
    return const {};
  }
  return _stringMap(value, field);
}

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('$key 必须是整数');
}

double _requireDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num) {
    return value.toDouble();
  }
  throw FormatException('$key 必须是数字');
}

bool _requireBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) {
    return value;
  }
  throw FormatException('$key 必须是布尔值');
}

bool? _optionalBoolValue(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is bool) {
    return value;
  }
  throw const FormatException('rhyme_consistent 必须是布尔值或 null');
}

List<Object?> _requireList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('$field 必须是数组');
  }
  return value.cast<Object?>();
}

List<String> _stringList(Object? value, String field) {
  return _requireList(value, field)
      .map((item) {
        if (item is String) {
          return item;
        }
        throw FormatException('$field[] 必须是字符串');
      })
      .toList(growable: false);
}

List<String> _optionalStringList(Object? value, String field) {
  if (value == null) {
    return const [];
  }
  return _stringList(value, field);
}

List<int> _optionalIntList(Object? value, String field) {
  if (value == null) {
    return const [];
  }
  return _requireList(value, field)
      .map((item) {
        if (item is int) {
          return item;
        }
        throw FormatException('$field[] 必须是整数');
      })
      .toList(growable: false);
}

List<T> _parseObjectList<T>(
  Object? value,
  String field,
  T Function(Map<String, dynamic> item) parser,
) {
  return List<T>.unmodifiable(
    _requireList(
      value,
      field,
    ).map((item) => parser(_requireMap(item, '$field[]'))),
  );
}

final RegExp _reverseIgnored = RegExp(
  r'[\s\u3000，。！？；：、,.!?;:（）()\[\]【】《》〈〉“”‘’\x27\x22—…·]',
);

String _normalizeReverseText(String input) {
  return input.replaceAll(_reverseIgnored, '');
}
