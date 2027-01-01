class ReferenceIndexManifest {
  const ReferenceIndexManifest({
    required this.indexId,
    required this.packageVersion,
    required this.packageDigest,
    required this.poetryRecords,
    required this.lexiconRecords,
    required this.allusionRecords,
    required this.tongjiaziRecords,
  });

  factory ReferenceIndexManifest.fromJson(Map<String, dynamic> json) {
    final stats = _requireMap(json['stats'], 'stats');
    return ReferenceIndexManifest(
      indexId: _requireString(json, 'index_id'),
      packageVersion: _requireString(json, 'package_version'),
      packageDigest: _requireString(json, 'package_digest'),
      poetryRecords: _requireInt(stats, 'poetry_records'),
      lexiconRecords: _requireInt(stats, 'lexicon_records'),
      allusionRecords: _requireInt(stats, 'allusion_records'),
      tongjiaziRecords: _requireInt(stats, 'tongjiazi_records'),
    );
  }

  final String indexId;
  final String packageVersion;
  final String packageDigest;
  final int poetryRecords;
  final int lexiconRecords;
  final int allusionRecords;
  final int tongjiaziRecords;
}

class ReferenceCitation {
  const ReferenceCitation({
    required this.evidenceId,
    required this.sourceId,
    required this.version,
    required this.license,
    required this.quote,
    required this.work,
    required this.chapter,
    required this.author,
    required this.dynasty,
  });

  factory ReferenceCitation.fromJson(Map<String, dynamic> json) {
    return ReferenceCitation(
      evidenceId: _requireString(json, 'evidence_id'),
      sourceId: _requireString(json, 'source_id'),
      version: _requireString(json, 'version'),
      license: _requireString(json, 'license'),
      quote: _requireString(json, 'quote'),
      work: _requireString(json, 'work'),
      chapter: _optionalString(json['chapter']),
      author: _optionalString(json['author']),
      dynasty: _optionalString(json['dynasty']),
    );
  }

  final String evidenceId;
  final String sourceId;
  final String version;
  final String license;
  final String quote;
  final String work;
  final String? chapter;
  final String? author;
  final String? dynasty;
}

class PoetryRecord {
  const PoetryRecord({
    required this.id,
    required this.workId,
    required this.title,
    required this.author,
    required this.dynasty,
    required this.genre,
    required this.text,
    required this.sourceId,
    required this.sourceRecordId,
    required this.version,
    required this.license,
    required this.licenseUrl,
    required this.reviewStatus,
  });

  factory PoetryRecord.fromJson(Map<String, dynamic> json) {
    return PoetryRecord(
      id: _requireString(json, 'id'),
      workId: _requireString(json, 'work_id'),
      title: _requireString(json, 'title'),
      author: _requireString(json, 'author'),
      dynasty: _requireString(json, 'dynasty'),
      genre: _requireString(json, 'genre'),
      text: _requireString(json, 'text'),
      sourceId: _requireString(json, 'source_id'),
      sourceRecordId: _requireString(json, 'source_record_id'),
      version: _requireString(json, 'version'),
      license: _requireString(json, 'license'),
      licenseUrl: _requireString(json, 'license_url'),
      reviewStatus: _requireString(json, 'review_status'),
    );
  }

  final String id;
  final String workId;
  final String title;
  final String author;
  final String dynasty;
  final String genre;
  final String text;
  final String sourceId;
  final String sourceRecordId;
  final String version;
  final String license;
  final String licenseUrl;
  final String reviewStatus;
}

class PoetryWorkGroup {
  const PoetryWorkGroup({
    required this.workId,
    required this.title,
    required this.author,
    required this.dynasty,
    required this.genre,
    required this.versions,
  });

  final String workId;
  final String title;
  final String author;
  final String dynasty;
  final String genre;
  final List<PoetryRecord> versions;

  bool matches(String query, String sourceId) {
    final normalized = query.trim();
    if (sourceId != '全部' &&
        !versions.any((version) => version.sourceId == sourceId)) {
      return false;
    }
    if (normalized.isEmpty) {
      return true;
    }
    if (title.contains(normalized) ||
        author.contains(normalized) ||
        dynasty.contains(normalized)) {
      return true;
    }
    return versions.any(
      (version) =>
          version.text.contains(normalized) ||
          version.sourceId.contains(normalized),
    );
  }
}

class LexiconRecord {
  const LexiconRecord({
    required this.id,
    required this.headword,
    required this.recordType,
    required this.aliases,
    required this.definition,
    required this.text,
    required this.meaningText,
    required this.reading,
    required this.pos,
    required this.title,
    required this.author,
    required this.work,
    required this.chapter,
    required this.dynasty,
    required this.reviewStatus,
    required this.sourceId,
    required this.sourceRecordId,
    required this.version,
    required this.license,
    required this.licenseUrl,
    required this.evidenceIds,
    required this.relatedEvidenceIds,
    required this.citations,
  });

  factory LexiconRecord.fromJson(Map<String, dynamic> json) {
    return LexiconRecord(
      id: _requireString(json, 'id'),
      headword: _requireString(json, 'headword'),
      recordType: _requireString(json, 'record_type'),
      aliases: _stringList(json['aliases'], 'aliases'),
      definition: _optionalString(json['definition']),
      text: _requireString(json, 'text'),
      meaningText: _optionalString(json['meaning_text']) ?? '',
      reading: _optionalString(json['reading']),
      pos: _stringList(json['pos'], 'pos'),
      title: _optionalString(json['title']),
      author: _optionalString(json['author']),
      work: _optionalString(json['work']),
      chapter: _optionalString(json['chapter']),
      dynasty: _optionalString(json['dynasty']),
      reviewStatus: _requireString(json, 'review_status'),
      sourceId: _requireString(json, 'source_id'),
      sourceRecordId: _requireString(json, 'source_record_id'),
      version: _requireString(json, 'version'),
      license: _requireString(json, 'license'),
      licenseUrl: _requireString(json, 'license_url'),
      evidenceIds: _stringList(json['evidence_ids'], 'evidence_ids'),
      relatedEvidenceIds: _stringList(
        json['related_evidence_ids'],
        'related_evidence_ids',
      ),
      citations: _parseCitationList(json['citations']),
    );
  }

  final String id;
  final String headword;
  final String recordType;
  final List<String> aliases;
  final String? definition;
  final String text;
  final String meaningText;
  final String? reading;
  final List<String> pos;
  final String? title;
  final String? author;
  final String? work;
  final String? chapter;
  final String? dynasty;
  final String reviewStatus;
  final String sourceId;
  final String sourceRecordId;
  final String version;
  final String license;
  final String licenseUrl;
  final List<String> evidenceIds;
  final List<String> relatedEvidenceIds;
  final List<ReferenceCitation> citations;

  bool get isOriginal => recordType == 'lexicon_original_text';

  bool get isCurated => recordType == 'lexicon_curated_definition';

  bool get isTongjiazi => recordType == 'tongjiazi';

  bool matches(String query) {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      return true;
    }
    final searchable = [
      headword,
      aliases.join(' '),
      definition ?? '',
      text,
      meaningText,
      reading ?? '',
      pos.join(' '),
      title ?? '',
      work ?? '',
      sourceId,
    ].join(' ');
    return searchable.contains(normalized);
  }
}

class LexiconHeadwordGroup {
  const LexiconHeadwordGroup({
    required this.headword,
    required this.originals,
    required this.curated,
  });

  final String headword;
  final List<LexiconRecord> originals;
  final List<LexiconRecord> curated;

  String get readingSummary {
    final readings = curated
        .map((record) => record.reading)
        .whereType<String>()
        .toSet()
        .toList(growable: false);
    return readings.isEmpty ? '未提供' : readings.join(' / ');
  }

  bool matches(String query) {
    return originals.any((record) => record.matches(query)) ||
        curated.any((record) => record.matches(query));
  }
}

class AllusionRecord {
  const AllusionRecord({
    required this.id,
    required this.headword,
    required this.aliases,
    required this.title,
    required this.author,
    required this.work,
    required this.chapter,
    required this.dynasty,
    required this.allusionFact,
    required this.definition,
    required this.text,
    required this.persons,
    required this.places,
    required this.citations,
    required this.evidenceIds,
    required this.reviewStatus,
    required this.sourceId,
    required this.version,
    required this.license,
    required this.licenseUrl,
  });

  factory AllusionRecord.fromJson(Map<String, dynamic> json) {
    return AllusionRecord(
      id: _requireString(json, 'id'),
      headword: _requireString(json, 'headword'),
      aliases: _stringList(json['aliases'], 'aliases'),
      title: _requireString(json, 'title'),
      author: _optionalString(json['author']),
      work: _optionalString(json['work']),
      chapter: _optionalString(json['chapter']),
      dynasty: _optionalString(json['dynasty']),
      allusionFact: _optionalString(json['allusion_fact']) ?? '',
      definition: _optionalString(json['definition']) ?? '',
      text: _requireString(json, 'text'),
      persons: _stringList(json['persons'], 'persons'),
      places: _stringList(json['places'], 'places'),
      citations: _parseCitationList(json['citations']),
      evidenceIds: _stringList(json['evidence_ids'], 'evidence_ids'),
      reviewStatus: _requireString(json, 'review_status'),
      sourceId: _requireString(json, 'source_id'),
      version: _requireString(json, 'version'),
      license: _requireString(json, 'license'),
      licenseUrl: _requireString(json, 'license_url'),
    );
  }

  final String id;
  final String headword;
  final List<String> aliases;
  final String title;
  final String? author;
  final String? work;
  final String? chapter;
  final String? dynasty;
  final String allusionFact;
  final String definition;
  final String text;
  final List<String> persons;
  final List<String> places;
  final List<ReferenceCitation> citations;
  final List<String> evidenceIds;
  final String reviewStatus;
  final String sourceId;
  final String version;
  final String license;
  final String licenseUrl;

  bool matches(String query) {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      return true;
    }
    final searchable = [
      headword,
      aliases.join(' '),
      title,
      author ?? '',
      work ?? '',
      dynasty ?? '',
      allusionFact,
      definition,
      text,
      persons.join(' '),
      places.join(' '),
    ].join(' ');
    return searchable.contains(normalized);
  }
}

class ReferenceIndexData {
  const ReferenceIndexData({
    required this.manifest,
    required this.poetryWorks,
    required this.lexiconRecords,
    required this.tongjiaziRecords,
    required this.allusionRecords,
  });

  final ReferenceIndexManifest manifest;
  final List<PoetryWorkGroup> poetryWorks;
  final List<LexiconRecord> lexiconRecords;
  final List<LexiconRecord> tongjiaziRecords;
  final List<AllusionRecord> allusionRecords;

  List<LexiconHeadwordGroup> get lexiconGroups {
    final orderedHeadwords = <String>[];
    final grouped = <String, List<LexiconRecord>>{};
    for (final record in lexiconRecords) {
      if (!grouped.containsKey(record.headword)) {
        orderedHeadwords.add(record.headword);
        grouped[record.headword] = [];
      }
      grouped[record.headword]!.add(record);
    }
    return [
      for (final headword in orderedHeadwords)
        LexiconHeadwordGroup(
          headword: headword,
          originals: grouped[headword]!
              .where((record) => record.isOriginal)
              .toList(growable: false),
          curated: grouped[headword]!
              .where((record) => record.isCurated)
              .toList(growable: false),
        ),
    ];
  }
}

List<PoetryWorkGroup> groupPoetryRecords(List<PoetryRecord> records) {
  final order = <String>[];
  final grouped = <String, List<PoetryRecord>>{};
  for (final record in records) {
    final key = record.workId.isNotEmpty ? record.workId : record.id;
    if (!grouped.containsKey(key)) {
      order.add(key);
      grouped[key] = [];
    }
    grouped[key]!.add(record);
  }
  return [
    for (final workId in order)
      PoetryWorkGroup(
        workId: workId,
        title: grouped[workId]!.first.title,
        author: grouped[workId]!.first.author,
        dynasty: grouped[workId]!.first.dynasty,
        genre: grouped[workId]!.first.genre,
        versions: List.unmodifiable(grouped[workId]!),
      ),
  ];
}

List<ReferenceCitation> _parseCitationList(Object? value) {
  if (value is! List) {
    return const [];
  }
  return List<ReferenceCitation>.unmodifiable(
    value.map(
      (item) => ReferenceCitation.fromJson(_requireMap(item, 'citations[]')),
    ),
  );
}

Map<String, dynamic> _requireMap(Object? value, String field) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw FormatException('$field 必须是对象');
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) {
    return value;
  }
  throw FormatException('$key 缺失或不是字符串');
}

String? _optionalString(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw const FormatException('可选字段必须是字符串或 null');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('$key 必须是整数');
}

List<String> _stringList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('$field 必须是数组');
  }
  return List<String>.unmodifiable(
    value.map((item) {
      if (item is String) {
        return item;
      }
      throw FormatException('$field[] 必须是字符串');
    }),
  );
}
