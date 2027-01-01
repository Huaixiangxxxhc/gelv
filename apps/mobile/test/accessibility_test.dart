import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/packages/local_works_store.dart';
import 'package:gelv_mobile/features/packages/package_manager.dart';
import 'package:gelv_mobile/features/packages/works_export_service.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/validation/report_export_service.dart';
import 'package:gelv_mobile/features/validation/validation_page.dart';
import 'package:gelv_mobile/mock/mock_assistant_adapter.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';
import 'package:gelv_mobile/navigation/app_shell.dart';
import 'package:gelv_mobile/services/file_picker_service.dart';
import 'package:gelv_mobile/services/share_service.dart';
import 'package:gelv_mobile/theme/app_theme.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

Future<Widget> _buildShell(
  WidgetTester tester, {
  ApiKeyStore? keyStore,
  RecordingShareService? shareService,
}) async {
  final validationAdapter = MockValidationAdapter();
  final assistantAdapter = MockAssistantAdapter();
  final spectraAdapter = SpectraMockAdapter();
  final referenceAdapter = ReferenceMockAdapter();
  final packageManager = PackageManager();
  await tester.runAsync(() async {
    for (final example in EngineSnapshotExample.values) {
      await validationAdapter.loadSnapshotText(example);
    }
    await assistantAdapter.loadScenario(AssistantScenario.grounded);
    await spectraAdapter.loadAll();
    await referenceAdapter.loadAll();
    await packageManager.load();
  });
  final resolvedKeyStore = keyStore ?? ApiKeyStore(InMemorySecureStore());
  final worksStore = LocalWorksStore();
  final worksExportService = WorksExportService(
    keyStore: resolvedKeyStore,
    worksStore: worksStore,
  );
  final resolvedShare = shareService ?? RecordingShareService();
  final reportExportService = ReportExportService(
    keyStore: resolvedKeyStore,
    shareService: resolvedShare,
  );
  return AppShell(
    validationAdapter: validationAdapter,
    assistantAdapter: assistantAdapter,
    spectraAdapter: spectraAdapter,
    referenceAdapter: referenceAdapter,
    packageManager: packageManager,
    worksStore: worksStore,
    exportService: worksExportService,
    reportExportService: reportExportService,
    filePickerService: const FileSelectorPickerService(),
    keyStore: resolvedKeyStore,
  );
}

Future<void> _sendShortcut(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Key? _focusedButtonKey() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) {
    return null;
  }
  final button =
      context.findAncestorWidgetOfExactType<FilledButton>() ??
      context.findAncestorWidgetOfExactType<OutlinedButton>() ??
      context.findAncestorWidgetOfExactType<TextButton>();
  return button?.key;
}

Future<Key?> _tabToButton(
  WidgetTester tester,
  Key target, {
  int maxTabs = 100,
}) async {
  for (var index = 0; index < maxTabs; index++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focused = _focusedButtonKey();
    if (focused == target) {
      return focused;
    }
  }
  return null;
}

void main() {
  testWidgets('Ctrl/Meta shortcuts switch all five primary destinations', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: await _buildShell(tester)),
    );
    await tester.pumpAndSettle();

    await _sendShortcut(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.digit2,
    );
    expect(find.byKey(const Key('spectra-section-catalogs')), findsOneWidget);

    await _sendShortcut(
      tester,
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.digit3,
    );
    expect(find.byKey(const Key('poetry-search-field')), findsOneWidget);

    await _sendShortcut(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.digit4,
    );
    expect(find.text('AI 助手已降级'), findsOneWidget);

    await _sendShortcut(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.digit5,
    );
    expect(
      find.byKey(const Key('settings-open-packages-button')),
      findsNothing,
    );

    await _sendShortcut(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.digit1,
    );
    expect(find.byKey(const Key('validation-text-field')), findsOneWidget);
  });

  testWidgets(
    'Tab traversal can focus and activate main buttons with Space and Enter',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: await _buildShell(tester)),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('validation-text-field')),
        '白日依山尽，黄河入海流。欲穷千里目，更上一层楼。',
      );
      await tester.pump();

      final validateKey = await _tabToButton(
        tester,
        const Key('validate-submit-button'),
        maxTabs: 50,
      );
      expect(validateKey, const Key('validate-submit-button'));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('validation-report-header')), findsOneWidget);

      final exportKey = await _tabToButton(
        tester,
        const Key('export-report-button'),
        maxTabs: 100,
      );
      expect(exportKey, const Key('export-report-button'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-export-preview')), findsOneWidget);
    },
  );

  testWidgets('Escape closes the API key delete confirmation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey('focus-secret-value');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: await _buildShell(tester, keyStore: keyStore),
      ),
    );
    await tester.pumpAndSettle();
    await _sendShortcut(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.digit5,
    );

    final deleteButton = find.byKey(const Key('settings-delete-button'));
    await tester.ensureVisible(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('删除 API Key？'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('删除 API Key？'), findsNothing);
    expect(find.byKey(const Key('settings-delete-button')), findsOneWidget);
    expect(await keyStore.hasKey(), isTrue);
  });

  testWidgets('key screens remain overflow-free at 200 percent text scaling', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey('mock-memory-only');
    final shell = await _buildShell(tester, keyStore: keyStore);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: shell,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.byKey(const Key('validation-text-field')),
      '孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。',
    );
    await tester.pump();
    final validateButton = find.byKey(const Key('validate-submit-button'));
    await tester.ensureVisible(validateButton);
    await tester.pumpAndSettle();
    await tester.tap(validateButton);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final destination in const ['谱韵', '资料', 'AI 助手', '设置']) {
      await tester.tap(find.text(destination).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: destination);
    }

    expect(
      find.byKey(const Key('settings-open-packages-button')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    tester.view.physicalSize = const Size(1280, 800);
    final desktopShell = await _buildShell(tester, keyStore: keyStore);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: desktopShell,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'status, score, live regions, buttons, and tooltips expose semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 1400);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adapter = MockValidationAdapter();
      await tester.runAsync(() async {
        for (final example in EngineSnapshotExample.values) {
          await adapter.loadSnapshotText(example);
        }
      });
      final keyStore = ApiKeyStore(InMemorySecureStore());
      final exportService = ReportExportService(
        keyStore: keyStore,
        shareService: RecordingShareService(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ValidationPage(
              adapter: adapter,
              exportService: exportService,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final emptyNode = tester.getSemantics(find.text('尚未输入诗文'));
      expect(emptyNode.flagsCollection.isLiveRegion, isTrue);
      expect(
        tester
            .getSemantics(find.byKey(const Key('validate-submit-button')))
            .label,
        contains('校验'),
      );

      await tester.enterText(
        find.byKey(const Key('validation-text-field')),
        '孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('validate-submit-button')));
      await tester.pumpAndSettle();

      final statusNode = tester.getSemantics(
        find.byKey(const Key('report-status-badge')),
      );
      expect(statusNode.label, contains('待确认'));
      final scoreNode = tester.getSemantics(find.text('得分 100%'));
      expect(scoreNode.label, contains('读音路径得分'));
      expect(scoreNode.value, '100%');
      expect(find.byTooltip('导出 JSON 校验报告'), findsOneWidget);
      expect(find.byTooltip('分享当前 JSON 导出文本'), findsOneWidget);

      expect(
        find.byKey(const Key('validation-simulate-failure')),
        findsNothing,
      );
      handle.dispose();
    },
  );
}
