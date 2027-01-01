import 'dart:convert';

enum ValidationStatus {
  pass('pass', '通过'),
  fail('fail', '不通过'),
  pending('pending', '待确认');

  const ValidationStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ValidationStatus fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知校验状态：$value');
  }
}

enum ValidationProfile {
  strict('strict', '严格'),
  loose('loose', '宽松');

  const ValidationProfile(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ValidationProfile fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知校验严格度：$value');
  }
}

enum Genre {
  shi('shi', '诗'),
  ci('ci', '词'),
  qu('qu', '曲'),
  duilian('duilian', '对联'),
  auto('auto', '自动识别');

  const Genre(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static Genre fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知文体：$value');
  }
}

enum Tone {
  flat('平'),
  oblique('仄'),
  flexible('中'),
  entering('入'),
  unknown('?');

  const Tone(this.wireValue);

  final String wireValue;

  static Tone fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知平仄符号：$value');
  }
}

enum Severity {
  error('error', '不通过'),
  warning('warning', '提示'),
  info('info', '信息');

  const Severity(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static Severity fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知严重级别：$value');
  }
}

enum PathStatus {
  valid('valid', '可行'),
  invalid('invalid', '不合律'),
  pending('pending', '待确认');

  const PathStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static PathStatus fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知读音路径状态：$value');
  }
}

enum IssueStatus {
  confirmed('confirmed', '确定'),
  pending('pending', '待确认');

  const IssueStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static IssueStatus fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知问题状态：$value');
  }
}

enum InputScript {
  auto('auto'),
  simplified('simplified'),
  traditional('traditional');

  const InputScript(this.wireValue);

  final String wireValue;

  static InputScript fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知字形：$value');
  }
}

class ValidationReport {
  const ValidationReport({
    required this.schemaVersion,
    required this.input,
    required this.status,
    required this.profile,
    required this.recognized,
    required this.candidates,
    required this.lines,
    required this.issues,
    required this.readingPaths,
    required this.sources,
    required this.datasetVersion,
    this.reportId,
    this.generatedAt,
    this.explain,
  });

  factory ValidationReport.fromJson(Map<String, dynamic> json) {
    final status = ValidationStatus.fromWire(_requireString(json, 'status'));
    final report = ValidationReport(
      schemaVersion: _requireString(json, 'schema_version'),
      reportId: _optionalString(json, 'report_id'),
      generatedAt: _optionalString(json, 'generated_at'),
      input: ValidationInput.fromJson(_requireMap(json['input'], 'input')),
      status: status,
      profile: ValidationProfile.fromWire(_requireString(json, 'profile')),
      recognized: RecognizedForm.fromJsonOrNull(
        _optionalMap(json['recognized'], 'recognized'),
      ),
      candidates: _parseObjectList(
        json['candidates'],
        'candidates',
        Candidate.fromJson,
      ),
      lines: _parseObjectList(json['lines'], 'lines', ValidationLine.fromJson),
      issues: _parseObjectList(json['issues'], 'issues', Issue.fromJson),
      readingPaths: _parseObjectList(
        json['reading_paths'],
        'reading_paths',
        ReadingPath.fromJson,
      ),
      sources: _parseObjectList(json['sources'], 'sources', SourceRef.fromJson),
      datasetVersion: DatasetVersion.fromJson(
        _requireMap(json['dataset_version'], 'dataset_version'),
      ),
      explain: _optionalString(json, 'explain'),
    );

    if (report.lines.isEmpty) {
      throw const FormatException('lines 至少需要包含一句');
    }
    if (report.status == ValidationStatus.pending &&
        report.readingPaths.length < 2) {
      throw const FormatException('pending 报告至少需要两条 reading_paths');
    }
    if (report.status == ValidationStatus.fail &&
        !report.issues.any((item) => item.severity == Severity.error)) {
      throw const FormatException('fail 报告至少需要一条 error 级别问题');
    }

    return report;
  }

  final String schemaVersion;
  final String? reportId;
  final String? generatedAt;
  final ValidationInput input;
  final ValidationStatus status;
  final ValidationProfile profile;
  final RecognizedForm? recognized;
  final List<Candidate> candidates;
  final List<ValidationLine> lines;
  final List<Issue> issues;
  final List<ReadingPath> readingPaths;
  final List<SourceRef> sources;
  final DatasetVersion datasetVersion;
  final String? explain;

  ValidationReport copyWith({ValidationProfile? profile}) {
    final nextProfile = profile ?? this.profile;
    return ValidationReport(
      schemaVersion: schemaVersion,
      reportId: reportId,
      generatedAt: generatedAt,
      input: input.copyWith(profile: nextProfile),
      status: status,
      profile: nextProfile,
      recognized: recognized,
      candidates: candidates,
      lines: lines,
      issues: issues,
      readingPaths: readingPaths,
      sources: sources,
      datasetVersion: datasetVersion,
      explain: explain,
    );
  }
}

ValidationReport parseValidationReport(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('校验报告顶层必须是 JSON 对象');
  }
  return ValidationReport.fromJson(decoded);
}

class ValidationInput {
  const ValidationInput({
    required this.text,
    this.genre,
    this.profile,
    this.rhymeSystem,
    this.script,
    this.includeExplain,
  });

  factory ValidationInput.fromJson(Map<String, dynamic> json) {
    final text = _requireNonEmptyString(json, 'text');
    return ValidationInput(
      text: text,
      genre: _optionalEnum(json, 'genre', Genre.fromWire),
      profile: _optionalEnum(json, 'profile', ValidationProfile.fromWire),
      rhymeSystem: _optionalString(json, 'rhyme_system'),
      script: _optionalEnum(json, 'script', InputScript.fromWire),
      includeExplain: _optionalBool(json, 'include_explain'),
    );
  }

  final String text;
  final Genre? genre;
  final ValidationProfile? profile;
  final String? rhymeSystem;
  final InputScript? script;
  final bool? includeExplain;

  ValidationInput copyWith({ValidationProfile? profile}) {
    return ValidationInput(
      text: text,
      genre: genre,
      profile: profile ?? this.profile,
      rhymeSystem: rhymeSystem,
      script: script,
      includeExplain: includeExplain,
    );
  }
}

class RecognizedForm {
  const RecognizedForm({
    required this.genre,
    required this.form,
    this.variantId,
    this.standard,
    this.confidence,
  });

  factory RecognizedForm.fromJson(Map<String, dynamic> json) {
    return RecognizedForm(
      genre: Genre.fromWire(_requireString(json, 'genre')),
      form: _requireString(json, 'form'),
      variantId: _optionalString(json, 'variant_id'),
      standard: _optionalString(json, 'standard'),
      confidence: _optionalUnitDouble(json, 'confidence'),
    );
  }

  static RecognizedForm? fromJsonOrNull(Map<String, dynamic>? json) {
    return json == null ? null : RecognizedForm.fromJson(json);
  }

  final Genre genre;
  final String form;
  final String? variantId;
  final String? standard;
  final double? confidence;
}

class Candidate {
  const Candidate({
    required this.form,
    required this.score,
    required this.matched,
    required this.conflicts,
    this.genre,
    this.variantId,
  });

  factory Candidate.fromJson(Map<String, dynamic> json) {
    return Candidate(
      genre: _optionalEnum(json, 'genre', Genre.fromWire),
      form: _requireString(json, 'form'),
      variantId: _optionalString(json, 'variant_id'),
      score: _requireUnitDouble(json, 'score'),
      matched: _optionalStringList(json, 'matched'),
      conflicts: _optionalStringList(json, 'conflicts'),
    );
  }

  final Genre? genre;
  final String form;
  final String? variantId;
  final double score;
  final List<String> matched;
  final List<String> conflicts;
}

class ValidationLine {
  const ValidationLine({
    required this.index,
    required this.text,
    required this.tones,
    required this.chars,
    required this.issueIds,
    this.rhyme,
    this.rhymeGroup,
  });

  factory ValidationLine.fromJson(Map<String, dynamic> json) {
    final tones = _parsePlainList(
      json['tones'],
      'tones',
      (value) => Tone.fromWire(_expectString(value, 'tones[]')),
    );
    if (tones.isEmpty) {
      throw const FormatException('tones 至少需要一个平仄符号');
    }

    return ValidationLine(
      index: _requireInt(json, 'index', minimum: 1),
      text: _requireString(json, 'text'),
      tones: tones,
      rhyme: _optionalString(json, 'rhyme'),
      rhymeGroup: _optionalString(json, 'rhyme_group'),
      chars: _parseOptionalObjectList(
        json['chars'],
        'chars',
        ValidationChar.fromJson,
      ),
      issueIds: _optionalStringList(json, 'issue_ids'),
    );
  }

  final int index;
  final String text;
  final List<Tone> tones;
  final String? rhyme;
  final String? rhymeGroup;
  final List<ValidationChar> chars;
  final List<String> issueIds;
}

class ValidationChar {
  const ValidationChar({
    required this.index,
    required this.char,
    required this.tone,
    required this.candidates,
    this.pinyin,
    this.rhyme,
    this.ok,
  });

  factory ValidationChar.fromJson(Map<String, dynamic> json) {
    return ValidationChar(
      index: _requireInt(json, 'index', minimum: 0),
      char: _requireNonEmptyString(json, 'char'),
      tone: Tone.fromWire(_requireString(json, 'tone')),
      pinyin: _optionalString(json, 'pinyin'),
      rhyme: _optionalString(json, 'rhyme'),
      ok: _optionalBool(json, 'ok'),
      candidates: _parseOptionalObjectList(
        json['candidates'],
        'candidates',
        CharCandidate.fromJson,
      ),
    );
  }

  final int index;
  final String char;
  final Tone tone;
  final String? pinyin;
  final String? rhyme;
  final bool? ok;
  final List<CharCandidate> candidates;
}

class CharCandidate {
  const CharCandidate({
    required this.tone,
    required this.pinyin,
    required this.sourceId,
    this.rhyme,
    this.confidence,
  });

  factory CharCandidate.fromJson(Map<String, dynamic> json) {
    return CharCandidate(
      tone: Tone.fromWire(_requireString(json, 'tone')),
      pinyin: _requireString(json, 'pinyin'),
      rhyme: _optionalString(json, 'rhyme'),
      sourceId: _requireString(json, 'source_id'),
      confidence: _optionalUnitDouble(json, 'confidence'),
    );
  }

  final Tone tone;
  final String pinyin;
  final String? rhyme;
  final String sourceId;
  final double? confidence;
}

class Issue {
  const Issue({
    required this.issueId,
    required this.ruleId,
    required this.ruleType,
    required this.severity,
    required this.message,
    this.line,
    this.charIndex,
    this.expected,
    this.actual,
    this.suggestion,
    this.status,
    this.source,
  });

  factory Issue.fromJson(Map<String, dynamic> json) {
    return Issue(
      issueId: _requireString(json, 'issue_id'),
      ruleId: _requireString(json, 'rule_id'),
      ruleType: _requireString(json, 'rule_type'),
      severity: Severity.fromWire(_requireString(json, 'severity')),
      line: _optionalInt(json, 'line', minimum: 1),
      charIndex: _optionalInt(json, 'char_index', minimum: 0),
      expected: _optionalString(json, 'expected'),
      actual: _optionalString(json, 'actual'),
      message: _requireString(json, 'message'),
      suggestion: _optionalString(json, 'suggestion'),
      status: _optionalEnum(json, 'status', IssueStatus.fromWire),
      source: SourceRef.fromJsonOrNull(_optionalMap(json['source'], 'source')),
    );
  }

  final String issueId;
  final String ruleId;
  final String ruleType;
  final Severity severity;
  final int? line;
  final int? charIndex;
  final String? expected;
  final String? actual;
  final String message;
  final String? suggestion;
  final IssueStatus? status;
  final SourceRef? source;
}

class ReadingPath {
  const ReadingPath({
    required this.pathId,
    required this.status,
    required this.score,
    required this.chars,
    required this.violations,
    this.label,
    this.selection,
  });

  factory ReadingPath.fromJson(Map<String, dynamic> json) {
    return ReadingPath(
      pathId: _requireString(json, 'path_id'),
      label: _optionalString(json, 'label'),
      status: PathStatus.fromWire(_requireString(json, 'status')),
      score: _requireUnitDouble(json, 'score'),
      selection: _optionalString(json, 'selection'),
      chars: _parseObjectList(json['chars'], 'chars', ReadingPathChar.fromJson),
      violations: _optionalStringList(json, 'violations'),
    );
  }

  final String pathId;
  final String? label;
  final PathStatus status;
  final double score;
  final String? selection;
  final List<ReadingPathChar> chars;
  final List<String> violations;
}

class ReadingPathChar {
  const ReadingPathChar({
    required this.line,
    required this.charIndex,
    required this.char,
    required this.tone,
    required this.pinyin,
    this.rhyme,
  });

  factory ReadingPathChar.fromJson(Map<String, dynamic> json) {
    return ReadingPathChar(
      line: _requireInt(json, 'line', minimum: 1),
      charIndex: _requireInt(json, 'char_index', minimum: 0),
      char: _requireString(json, 'char'),
      tone: Tone.fromWire(_requireString(json, 'tone')),
      pinyin: _requireString(json, 'pinyin'),
      rhyme: _optionalString(json, 'rhyme'),
    );
  }

  final int line;
  final int charIndex;
  final String char;
  final Tone tone;
  final String pinyin;
  final String? rhyme;
}

class SourceRef {
  const SourceRef({
    required this.sourceId,
    this.title,
    this.version,
    this.url,
    this.license,
    this.snapshot,
  });

  factory SourceRef.fromJson(Map<String, dynamic> json) {
    return SourceRef(
      sourceId: _requireNonEmptyString(json, 'source_id'),
      title: _optionalString(json, 'title'),
      version: _optionalString(json, 'version'),
      url: _optionalString(json, 'url'),
      license: _optionalString(json, 'license'),
      snapshot: _optionalString(json, 'snapshot'),
    );
  }

  static SourceRef? fromJsonOrNull(Map<String, dynamic>? json) {
    return json == null ? null : SourceRef.fromJson(json);
  }

  final String sourceId;
  final String? title;
  final String? version;
  final String? url;
  final String? license;
  final String? snapshot;
}

class DatasetVersion {
  const DatasetVersion({
    required this.id,
    required this.version,
    this.schemaVersion,
    this.checksum,
  });

  factory DatasetVersion.fromJson(Map<String, dynamic> json) {
    return DatasetVersion(
      id: _requireNonEmptyString(json, 'id'),
      version: _requireNonEmptyString(json, 'version'),
      schemaVersion: _optionalString(json, 'schema_version'),
      checksum: _optionalString(json, 'checksum'),
    );
  }

  final String id;
  final String version;
  final String? schemaVersion;
  final String? checksum;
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

String _requireNonEmptyString(Map<String, dynamic> json, String key) {
  final value = _requireString(json, key);
  if (value.isEmpty) {
    throw FormatException('$key 不能为空');
  }
  return value;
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

bool? _optionalBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is bool) {
    return value;
  }
  throw FormatException('$key 必须是布尔值');
}

int _requireInt(Map<String, dynamic> json, String key, {int? minimum}) {
  final value = _asInt(json[key], key);
  if (minimum != null && value < minimum) {
    throw FormatException('$key 不能小于 $minimum');
  }
  return value;
}

int? _optionalInt(Map<String, dynamic> json, String key, {int? minimum}) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  final parsed = _asInt(value, key);
  if (minimum != null && parsed < minimum) {
    throw FormatException('$key 不能小于 $minimum');
  }
  return parsed;
}

int _asInt(Object? value, String key) {
  if (value is int) {
    return value;
  }
  if (value is num && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw FormatException('$key 必须是整数');
}

double _requireUnitDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num) {
    throw FormatException('$key 必须是数字');
  }
  final parsed = value.toDouble();
  if (parsed < 0 || parsed > 1) {
    throw FormatException('$key 必须在 0 到 1 之间');
  }
  return parsed;
}

double? _optionalUnitDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! num) {
    throw FormatException('$key 必须是数字');
  }
  final parsed = value.toDouble();
  if (parsed < 0 || parsed > 1) {
    throw FormatException('$key 必须在 0 到 1 之间');
  }
  return parsed;
}

T? _optionalEnum<T>(
  Map<String, dynamic> json,
  String key,
  T Function(String value) parser,
) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  return parser(_expectString(value, key));
}

String _expectString(Object? value, String field) {
  if (value is String) {
    return value;
  }
  throw FormatException('$field 必须是字符串');
}

List<Object?> _requireList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('$field 必须是数组');
  }
  return value.cast<Object?>();
}

List<T> _parsePlainList<T>(
  Object? value,
  String field,
  T Function(Object? item) parser,
) {
  final items = _requireList(value, field);
  return List<T>.unmodifiable(items.map(parser));
}

List<String> _optionalStringList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  return _parsePlainList(value, key, (item) => _expectString(item, '$key[]'));
}

List<T> _parseObjectList<T>(
  Object? value,
  String field,
  T Function(Map<String, dynamic> item) parser,
) {
  final items = _requireList(value, field);
  return List<T>.unmodifiable(
    items.map((item) => parser(_requireMap(item, '$field[]'))),
  );
}

List<T> _parseOptionalObjectList<T>(
  Object? value,
  String field,
  T Function(Map<String, dynamic> item) parser,
) {
  if (value == null) {
    return List<T>.empty(growable: false);
  }
  return _parseObjectList(value, field, parser);
}
