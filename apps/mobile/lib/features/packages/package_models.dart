enum PackageState {
  notInstalled('未安装'),
  installed('已安装'),
  updateAvailable('可更新');

  const PackageState(this.label);

  final String label;
}

class DataPackageVersion {
  const DataPackageVersion({
    required this.version,
    required this.sizeBytes,
    required this.checksum,
    required this.artifactChecksum,
    required this.releaseNotes,
  });

  factory DataPackageVersion.fromJson(Map<String, dynamic> json) {
    return DataPackageVersion(
      version: _requireString(json, 'version'),
      sizeBytes: _requireInt(json, 'size_bytes'),
      checksum: _requireString(json, 'checksum'),
      artifactChecksum: _requireString(json, 'artifact_checksum'),
      releaseNotes: _requireString(json, 'release_notes'),
    );
  }

  final String version;
  final int sizeBytes;
  final String checksum;
  final String artifactChecksum;
  final String releaseNotes;

  bool get checksumMatches => checksum == artifactChecksum;

  String get checksumShort {
    final body = checksum.replaceFirst('sha256:', '');
    if (body.length <= 12) {
      return checksum;
    }
    return 'sha256:${body.substring(0, 6)}…${body.substring(body.length - 6)}';
  }
}

class DataPackageInfo {
  const DataPackageInfo({
    required this.id,
    required this.name,
    required this.description,
    required this.isBase,
    required this.sourceId,
    required this.license,
    required this.initialVersion,
    required this.components,
    required this.versions,
  });

  factory DataPackageInfo.fromJson(Map<String, dynamic> json) {
    final versionsRaw = json['versions'];
    if (versionsRaw is! List) {
      throw const FormatException('versions 必须是数组');
    }
    return DataPackageInfo(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      description: _requireString(json, 'description'),
      isBase: _requireBool(json, 'is_base'),
      sourceId: _requireString(json, 'source_id'),
      license: _requireString(json, 'license'),
      initialVersion: _optionalString(json['initial_version']),
      components: _stringList(json['components'], 'components'),
      versions: List.unmodifiable(
        versionsRaw.map(
          (item) => DataPackageVersion.fromJson(_requireMap(item)),
        ),
      ),
    );
  }

  final String id;
  final String name;
  final String description;
  final bool isBase;
  final String sourceId;
  final String license;
  final String? initialVersion;
  final List<String> components;
  final List<DataPackageVersion> versions;

  DataPackageVersion get latestVersion => versions.last;

  DataPackageVersion? findVersion(String? version) {
    if (version == null) {
      return null;
    }
    for (final item in versions) {
      if (item.version == version) {
        return item;
      }
    }
    return null;
  }
}

class PackageCatalog {
  const PackageCatalog({
    required this.schemaVersion,
    required this.catalogVersion,
    required this.packages,
  });

  factory PackageCatalog.fromJson(Map<String, dynamic> json) {
    final packagesRaw = json['packages'];
    if (packagesRaw is! List) {
      throw const FormatException('packages 必须是数组');
    }
    return PackageCatalog(
      schemaVersion: _requireString(json, 'schema_version'),
      catalogVersion: _requireString(json, 'catalog_version'),
      packages: List.unmodifiable(
        packagesRaw.map((item) => DataPackageInfo.fromJson(_requireMap(item))),
      ),
    );
  }

  final String schemaVersion;
  final String catalogVersion;
  final List<DataPackageInfo> packages;
}

class PackageView {
  const PackageView({
    required this.info,
    required this.currentVersion,
    required this.previousVersion,
    required this.state,
  });

  final DataPackageInfo info;
  final DataPackageVersion? currentVersion;
  final DataPackageVersion? previousVersion;
  final PackageState state;

  bool get canRollback => previousVersion != null;
  bool get canDelete => !info.isBase && currentVersion != null;
}

class PackageHistoryEvent {
  const PackageHistoryEvent({
    required this.packageId,
    required this.action,
    required this.timestamp,
    required this.message,
    this.fromVersion,
    this.toVersion,
  });

  final String packageId;
  final String action;
  final String timestamp;
  final String message;
  final String? fromVersion;
  final String? toVersion;
}

Map<String, dynamic> _requireMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw const FormatException('字段必须是对象');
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

bool _requireBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) {
    return value;
  }
  throw FormatException('$key 必须是布尔值');
}

List<String> _stringList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('$field 必须是数组');
  }
  return List.unmodifiable(
    value.map(
      (item) =>
          item is String ? item : throw FormatException('$field[] 必须是字符串'),
    ),
  );
}
