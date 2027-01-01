import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/packages/local_works_store.dart';
import 'package:gelv_mobile/features/packages/package_manager.dart';
import 'package:gelv_mobile/features/packages/package_manager_page.dart';
import 'package:gelv_mobile/features/packages/works_export_service.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/services/file_picker_service.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

class _FakeFilePickerService implements FilePickerService {
  PickedTextFile? picked;
  bool saveSucceeds = true;
  bool throwOnPick = false;
  bool throwOnSave = false;
  String? lastSavedName;
  String? lastSavedContents;

  @override
  Future<PickedTextFile?> pickJsonFile() async {
    if (throwOnPick) {
      throw const FilePickerException('无法读取所选文件：权限被拒绝或文件已损坏。');
    }
    return picked;
  }

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String contents,
  }) async {
    if (throwOnSave) {
      throw const FilePickerException('导出文件保存失败：权限被拒绝或目标位置不可写。');
    }
    lastSavedName = suggestedName;
    lastSavedContents = contents;
    return saveSucceeds;
  }
}

void _configureView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1100, 3000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<PackageManager> _warmManager(
  WidgetTester tester, {
  Duration operationDelay = Duration.zero,
}) async {
  final manager = PackageManager(operationDelay: operationDelay);
  await tester.runAsync(manager.load);
  return manager;
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required PackageManager manager,
  required LocalWorksStore worksStore,
  required WorksExportService exportService,
  FilePickerService? filePickerService,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PackageManagerPage(
        manager: manager,
        worksStore: worksStore,
        exportService: exportService,
        filePickerService: filePickerService,
      ),
    ),
  );
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('updates and rolls back a package with version history', (
    tester,
  ) async {
    _configureView(tester);
    final manager = await _warmManager(tester);
    final worksStore = LocalWorksStore();
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final exportService = WorksExportService(
      keyStore: keyStore,
      worksStore: worksStore,
    );
    await _pumpPage(
      tester,
      manager: manager,
      worksStore: worksStore,
      exportService: exportService,
    );

    expect(find.byKey(const Key('package-card-poetry-core')), findsOneWidget);
    expect(find.byKey(const Key('package-card-lexicon-core')), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const Key('package-update-poetry-core')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('package-card-poetry-core')),
        matching: find.text('当前版本：2.0.0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('package-rollback-poetry-core')),
      findsOneWidget,
    );

    await _tapVisible(
      tester,
      find.byKey(const Key('package-rollback-poetry-core')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('package-card-poetry-core')),
        matching: find.text('当前版本：1.0.0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('package-history-poetry-core-rollback')),
      findsOneWidget,
    );
  });

  testWidgets('bad checksum preserves old version and draft survives update', (
    tester,
  ) async {
    _configureView(tester);
    final manager = await _warmManager(tester);
    final worksStore = LocalWorksStore();
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final exportService = WorksExportService(
      keyStore: keyStore,
      worksStore: worksStore,
    );
    await _pumpPage(
      tester,
      manager: manager,
      worksStore: worksStore,
      exportService: exportService,
    );

    await tester.enterText(
      find.byKey(const Key('draft-title-field')),
      '更新保留草稿',
    );
    await tester.enterText(
      find.byKey(const Key('draft-text-field')),
      '床前明月光，疑是地上霜。',
    );
    await _tapVisible(tester, find.byKey(const Key('save-draft-button')));
    expect(find.text('更新保留草稿'), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const Key('package-update-poetry-core')),
    );
    expect(find.text('更新保留草稿'), findsOneWidget);
    expect(find.text('床前明月光，疑是地上霜。'), findsWidgets);

    await _tapVisible(
      tester,
      find.byKey(const Key('package-update-spectrum-core')),
    );
    expect(find.textContaining('校验和不匹配'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('package-card-spectrum-core')),
        matching: find.text('当前版本：1.0.0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'exports redacted JSON and imports with local conflict priority',
    (tester) async {
      _configureView(tester);
      const secret = 'export-secret-value';
      final manager = await _warmManager(tester);
      final worksStore = LocalWorksStore();
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(secret);
      final exportService = WorksExportService(
        keyStore: keyStore,
        worksStore: worksStore,
      );
      await _pumpPage(
        tester,
        manager: manager,
        worksStore: worksStore,
        exportService: exportService,
      );

      await tester.enterText(
        find.byKey(const Key('draft-title-field')),
        '凭据脱敏草稿',
      );
      await tester.enterText(
        find.byKey(const Key('draft-text-field')),
        'Authorization: Bearer $secret',
      );
      await _tapVisible(tester, find.byKey(const Key('save-draft-button')));
      await _tapVisible(tester, find.byKey(const Key('export-json-button')));

      final previewWidget = tester.widget<SelectableText>(
        find.byKey(const Key('export-json-preview')),
      );
      final preview = previewWidget.data!;
      expect(preview, isNot(contains(secret)));
      expect(preview, contains('[REDACTED]'));

      final payload = jsonDecode(preview) as Map<String, dynamic>;
      final works = payload['works'] as List;
      works.add({
        'id': 'draft_imported',
        'title': '导入新诗稿',
        'text': '导入正文',
        'updated_at': '2026-12-30T11:00:00Z',
      });
      await tester.enterText(
        find.byKey(const Key('import-json-field')),
        jsonEncode(payload),
      );
      await _tapVisible(tester, find.byKey(const Key('import-json-button')));
      expect(find.textContaining('作品新增 1'), findsOneWidget);
      expect(find.text('导入新诗稿'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('import-json-field')),
        '{broken',
      );
      await _tapVisible(tester, find.byKey(const Key('import-json-button')));
      expect(find.textContaining('JSON 已损坏'), findsOneWidget);
    },
  );

  testWidgets(
    'offline mode disables downloads but keeps local state available',
    (tester) async {
      _configureView(tester);
      final manager = await _warmManager(tester);
      final worksStore = LocalWorksStore();
      final keyStore = ApiKeyStore(InMemorySecureStore());
      final exportService = WorksExportService(
        keyStore: keyStore,
        worksStore: worksStore,
      );
      await _pumpPage(
        tester,
        manager: manager,
        worksStore: worksStore,
        exportService: exportService,
      );

      await tester.tap(find.byKey(const Key('offline-mode-switch')));
      await tester.pumpAndSettle();

      expect(find.textContaining('离线：下载/更新/回滚/删除已禁用'), findsOneWidget);
      expect(find.textContaining('本地校验、谱韵、韵表、逆配、诗词库与词典仍可用'), findsWidgets);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('package-update-poetry-core')),
            )
            .onPressed,
        isNull,
      );
      expect(manager.viewOf('poetry-core').currentVersion?.version, '1.0.0');
      expect(worksStore.works, isNotEmpty);
    },
  );

  testWidgets(
    'file picker handles import/export success, cancel, and permission failure',
    (tester) async {
      _configureView(tester);
      const secret = 'file-export-secret';
      final manager = await _warmManager(tester);
      final worksStore = LocalWorksStore();
      worksStore.saveDraft(
        title: '脱敏文件草稿',
        text: 'Authorization: Bearer $secret',
      );
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(secret);
      final exportService = WorksExportService(
        keyStore: keyStore,
        worksStore: worksStore,
      );
      final picker = _FakeFilePickerService()
        ..picked = PickedTextFile(
          name: 'import.json',
          path: 'tmp/import.json',
          content: jsonEncode({
            'schema_version': '1.0.0',
            'exported_at': '2026-12-30T12:00:00Z',
            'works': [
              {
                'id': 'draft_from_file',
                'title': '文件导入草稿',
                'text': '来自文件',
                'updated_at': '2026-12-30T12:00:00Z',
              },
            ],
            'reports': <Object?>[],
          }),
        );

      await _pumpPage(
        tester,
        manager: manager,
        worksStore: worksStore,
        exportService: exportService,
        filePickerService: picker,
      );

      await _tapVisible(
        tester,
        find.byKey(const Key('pick-import-file-button')),
      );
      expect(find.textContaining('已读取 import.json'), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('import-json-button')));
      expect(find.text('文件导入草稿'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('export-file-button')));
      expect(picker.lastSavedName, startsWith('gelv-export-'));
      expect(picker.lastSavedContents, isNot(contains(secret)));
      expect(picker.lastSavedContents, contains('[REDACTED]'));
      expect(find.textContaining('已保存到所选文件'), findsOneWidget);

      picker.picked = null;
      picker.saveSucceeds = false;
      await _tapVisible(
        tester,
        find.byKey(const Key('pick-import-file-button')),
      );
      expect(find.text('已取消文件选择。'), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('export-file-button')));
      expect(find.textContaining('已取消导出文件保存'), findsOneWidget);

      picker.throwOnPick = true;
      picker.throwOnSave = true;
      await _tapVisible(
        tester,
        find.byKey(const Key('pick-import-file-button')),
      );
      expect(find.textContaining('无法读取所选文件'), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('export-file-button')));
      expect(find.textContaining('导出文件保存失败'), findsOneWidget);
    },
  );

  testWidgets('shows progress while updating and exposes load error state', (
    tester,
  ) async {
    _configureView(tester);
    final manager = await _warmManager(
      tester,
      operationDelay: const Duration(milliseconds: 250),
    );
    final worksStore = LocalWorksStore();
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final exportService = WorksExportService(
      keyStore: keyStore,
      worksStore: worksStore,
    );
    await _pumpPage(
      tester,
      manager: manager,
      worksStore: worksStore,
      exportService: exportService,
    );

    final updateButton = find.byKey(const Key('package-update-poetry-core'));
    await tester.ensureVisible(updateButton);
    await tester.pumpAndSettle();
    await tester.tap(updateButton);
    await tester.pump();
    expect(find.textContaining('正在处理数据包'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(manager.viewOf('poetry-core').currentVersion?.version, '2.0.0');

    final failing = PackageManager(simulateLoadFailure: true);
    await tester.pumpWidget(
      MaterialApp(
        home: PackageManagerPage(
          key: UniqueKey(),
          manager: failing,
          worksStore: worksStore,
          exportService: exportService,
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();
    expect(find.text('数据包目录加载失败'), findsOneWidget);
    expect(find.textContaining('模拟数据包目录加载失败'), findsOneWidget);
  });
}
