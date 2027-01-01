import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/packages/local_works_store.dart';
import 'package:gelv_mobile/features/packages/works_export_service.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test(
    'exports schema-valid JSON with secrets redacted by secure store',
    () async {
      const secret = 'export-secret-value';
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(secret);
      final worksStore = LocalWorksStore(seedDemoData: false)
        ..saveDraft(title: '含凭据测试文本', text: 'Authorization: Bearer $secret')
        ..saveReport(title: '报告', text: '校验通过');
      final service = WorksExportService(
        keyStore: keyStore,
        worksStore: worksStore,
      );

      final exported = await service.exportJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;

      expect(decoded['schema_version'], '1.0.0');
      expect(decoded['exported_at'], isA<String>());
      expect(decoded['works'], hasLength(1));
      expect(decoded['reports'], hasLength(1));
      expect(exported, isNot(contains(secret)));
      expect(exported, contains('[REDACTED]'));
    },
  );

  test(
    'imports valid data and skips same-id conflicts without overwriting local',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      final worksStore = LocalWorksStore(seedDemoData: false);
      final local = worksStore.saveDraft(
        id: 'draft_same',
        title: '本地草稿',
        text: '本地原文',
      );
      worksStore.saveReport(title: '本地报告', text: '本地报告原文');
      final service = WorksExportService(
        keyStore: keyStore,
        worksStore: worksStore,
      );
      final importPayload = jsonEncode({
        'schema_version': '1.0.0',
        'exported_at': '2026-12-30T10:00:00Z',
        'works': [
          {
            'id': 'draft_same',
            'title': '导入冲突草稿',
            'text': '不应覆盖本地',
            'updated_at': '2026-12-30T10:00:00Z',
          },
          {
            'id': 'draft_new',
            'title': '导入新草稿',
            'text': '新内容',
            'updated_at': '2026-12-30T10:00:00Z',
          },
        ],
        'reports': [
          {
            'id': 'report_1',
            'title': '冲突报告',
            'text': '跳过',
            'created_at': '2026-12-30T10:00:00Z',
          },
          {
            'id': 'report_new',
            'title': '导入新报告',
            'text': '新报告内容',
            'created_at': '2026-12-30T10:00:00Z',
          },
        ],
      });

      final result = await service.importJson(importPayload);

      expect(result.addedWorks, 1);
      expect(result.skippedWorks, 1);
      expect(result.addedReports, 1);
      expect(result.skippedReports, 1);
      expect(
        worksStore.works.firstWhere((item) => item.id == 'draft_same').text,
        local.text,
      );
      expect(worksStore.works.any((item) => item.id == 'draft_new'), isTrue);
    },
  );

  test('rejects corrupted, missing-field, and incompatible imports', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final worksStore = LocalWorksStore(seedDemoData: false);
    final service = WorksExportService(
      keyStore: keyStore,
      worksStore: worksStore,
    );

    await expectLater(
      service.importJson('{broken'),
      throwsA(isA<WorksImportException>()),
    );
    await expectLater(
      service.importJson(
        jsonEncode({
          'schema_version': '9.0.0',
          'exported_at': '2026-12-30T10:00:00Z',
          'works': <Object?>[],
          'reports': <Object?>[],
        }),
      ),
      throwsA(isA<WorksImportException>()),
    );
    await expectLater(
      service.importJson(
        jsonEncode({
          'schema_version': '1.0.0',
          'exported_at': '2026-12-30T10:00:00Z',
          'works': [
            {'id': 'missing_fields'},
          ],
          'reports': <Object?>[],
        }),
      ),
      throwsA(isA<WorksImportException>()),
    );
  });
}
