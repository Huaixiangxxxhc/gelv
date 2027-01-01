import 'dart:convert';

import '../settings/api_key_store.dart';
import 'local_works_store.dart';

class WorksImportException implements Exception {
  const WorksImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class WorksExportService {
  WorksExportService({required this.keyStore, required this.worksStore});

  static const String schemaVersion = '1.0.0';

  final ApiKeyStore keyStore;
  final LocalWorksStore worksStore;

  Future<String> exportJson() async {
    final payload = <String, Object?>{
      'schema_version': schemaVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'works': worksStore.works.map((item) => item.toJson()).toList(),
      'reports': worksStore.reports.map((item) => item.toJson()).toList(),
    };
    final raw = const JsonEncoder.withIndent('  ').convert(payload);
    return keyStore.redactForExport(raw);
  }

  Future<WorksImportResult> importJson(String raw) async {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const WorksImportException('导入失败：JSON 已损坏，无法解析。');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const WorksImportException('导入失败：顶层必须是 JSON 对象。');
    }
    final version = decoded['schema_version'];
    if (version is! String) {
      throw const WorksImportException('导入失败：缺少 schema_version。');
    }
    if (version != schemaVersion) {
      throw WorksImportException('导入失败：数据版本 $version 与本机 $schemaVersion 不兼容。');
    }
    if (decoded['exported_at'] is! String) {
      throw const WorksImportException('导入失败：缺少 exported_at。');
    }
    final worksRaw = decoded['works'];
    final reportsRaw = decoded['reports'];
    if (worksRaw is! List || reportsRaw is! List) {
      throw const WorksImportException('导入失败：works 与 reports 必须是数组。');
    }
    final works = <LocalWorkDraft>[];
    for (final item in worksRaw) {
      if (item is! Map<String, dynamic>) {
        throw const WorksImportException('导入失败：works[] 必须是对象。');
      }
      works.add(
        LocalWorkDraft(
          id: _required(item, 'id'),
          title: _required(item, 'title'),
          text: _required(item, 'text'),
          updatedAt: _required(item, 'updated_at'),
        ),
      );
    }
    final reports = <LocalReportRecord>[];
    for (final item in reportsRaw) {
      if (item is! Map<String, dynamic>) {
        throw const WorksImportException('导入失败：reports[] 必须是对象。');
      }
      reports.add(
        LocalReportRecord(
          id: _required(item, 'id'),
          title: _required(item, 'title'),
          text: _required(item, 'text'),
          createdAt: _required(item, 'created_at'),
        ),
      );
    }
    return worksStore.mergeImported(works: works, reports: reports);
  }

  String _required(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.isNotEmpty) {
      return value;
    }
    throw WorksImportException('导入失败：字段 $key 缺失或为空。');
  }
}
