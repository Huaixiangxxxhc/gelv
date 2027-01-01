import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/feature_matrix.dart';
import 'package:gelv_mobile/features/packages/local_works_store.dart';
import 'package:gelv_mobile/features/packages/package_manager.dart';
import 'package:gelv_mobile/features/packages/works_export_service.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/validation/report_export_service.dart';
import 'package:gelv_mobile/mock/mock_assistant_adapter.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';
import 'package:gelv_mobile/navigation/app_shell.dart';
import 'package:gelv_mobile/services/file_picker_service.dart';
import 'package:gelv_mobile/services/share_service.dart';
import 'package:gelv_mobile/theme/app_theme.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

Future<Widget> _buildShell(WidgetTester tester, {ApiKeyStore? keyStore}) async {
  final validation = MockValidationAdapter();
  final assistant = MockAssistantAdapter();
  final spectra = SpectraMockAdapter();
  final reference = ReferenceMockAdapter();
  final packageManager = PackageManager();
  final matrix = (await tester.runAsync(FeatureMatrix.load))!;
  await tester.runAsync(() async {
    for (final example in EngineSnapshotExample.values) {
      await validation.loadSnapshotText(example);
    }
    await assistant.loadScenario(AssistantScenario.grounded);
    await assistant.ask(question: '忆江南正体');
    await assistant.ask(question: '请校对格律：江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？');
    await spectra.loadAll();
    await reference.loadAll();
    await packageManager.load();
  });
  final resolvedKeyStore = keyStore ?? ApiKeyStore(InMemorySecureStore());
  final worksStore = LocalWorksStore();
  final worksExportService = WorksExportService(
    keyStore: resolvedKeyStore,
    worksStore: worksStore,
  );
  return AppShell(
    validationAdapter: validation,
    assistantAdapter: assistant,
    spectraAdapter: spectra,
    referenceAdapter: reference,
    packageManager: packageManager,
    worksStore: worksStore,
    exportService: worksExportService,
    reportExportService: ReportExportService(
      keyStore: resolvedKeyStore,
      shareService: RecordingShareService(),
    ),
    filePickerService: const FileSelectorPickerService(),
    keyStore: resolvedKeyStore,
    featureMatrix: matrix,
  );
}

Widget _scaledApp(Widget home, {double scale = 2.0}) {
  return MaterialApp(
    theme: AppTheme.light(),
    builder: (context, child) {
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      );
    },
    home: home,
  );
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _setDesktopViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _goTo(WidgetTester tester, String destination) async {
  await _tapVisible(tester, find.text(destination).last);
  expect(tester.takeException(), isNull, reason: '导航到 $destination');
}

void main() {
  testWidgets('spectra and reference detail views are overflow-free at 200%', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await tester.pumpWidget(_scaledApp(await _buildShell(tester)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _goTo(tester, '谱韵');
    expect(find.byKey(const Key('catalog-genre-qu')), findsNothing);
    await _tapVisible(
      tester,
      find.byKey(const Key('spectra-section-regulated')),
    );
    expect(find.byKey(const Key('regulated-verse-section')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tapVisible(tester, find.byKey(const Key('spectra-section-rhymes')));
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byKey(const Key('rhyme-char-search')), '看');
    await tester.pump();
    await _tapVisible(tester, find.byKey(const Key('rhyme-result-5')));
    expect(find.byKey(const Key('rhyme-group-detail')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tapVisible(tester, find.byKey(const Key('spectra-section-reverse')));
    await _tapVisible(
      tester,
      find.byKey(const Key('reverse-sample-complete_yijiangnan')),
    );
    expect(
      find.byKey(const Key('reverse-candidate-ci.yijiangnan.zhengti')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await _tapVisible(tester, find.byKey(const Key('spectra-section-script')));
    await _tapVisible(tester, find.byKey(const Key('script-example-button')));
    await _tapVisible(tester, find.byKey(const Key('script-convert-button')));
    expect(find.textContaining('差异 22 处'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _goTo(tester, '资料');
    await _tapVisible(
      tester,
      find.byKey(const Key('poetry-work-work_d824853a900403d7160c')),
    );
    expect(find.text('静夜思'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reference-section-lexicon')), findsNothing);
    await _tapVisible(
      tester,
      find.byKey(const Key('reference-section-allusion')),
    );
    await tester.enterText(
      find.byKey(const Key('reference-search-field')),
      '破釜沉舟',
    );
    await tester.pump();
    await _tapVisible(
      tester,
      find.byKey(const Key('allusion-allusion:all_1ef0b93d147930e5a807')),
    );
    expect(find.byKey(const Key('allusion-detail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistant and settings views are overflow-free at 200%', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey('mock-memory-only');
    await tester.pumpWidget(
      _scaledApp(await _buildShell(tester, keyStore: keyStore)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _goTo(tester, 'AI 助手');
    expect(find.byKey(const Key('mock-key-switch')), findsNothing);
    expect(find.byKey(const Key('assistant-simulate-delay')), findsNothing);
    expect(find.byKey(const Key('assistant-simulate-failure')), findsNothing);
    await tester.enterText(
      find.byKey(const Key('assistant-question-field')),
      '请校对格律：江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？',
    );
    await _tapVisible(tester, find.byKey(const Key('assistant-ask-button')));
    expect(
      find.byKey(const Key('assistant-verification-panel')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await _goTo(tester, '设置');
    await _tapVisible(tester, find.byKey(const Key('settings-modify-button')));
    expect(find.byKey(const Key('settings-key-field')), findsOneWidget);
    expect(tester.takeException(), isNull);

    expect(
      find.byKey(const Key('settings-open-packages-button')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'matrix badges, reverse score, and evidence card expose semantics',
    (tester) async {
      _setDesktopViewport(tester);
      final handle = tester.ensureSemantics();
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey('mock-memory-only');
      await tester.pumpWidget(
        _scaledApp(await _buildShell(tester, keyStore: keyStore), scale: 1.0),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('experimental-badge-ci')), findsNothing);
      expect(find.byKey(const Key('genre-qu-disabled')), findsNothing);

      await _tapVisible(tester, find.text('谱韵').last);
      expect(find.byKey(const Key('experimental-badge-spectra')), findsNothing);
      expect(
        find.byKey(const Key('spectra-section-regulated')),
        findsOneWidget,
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('spectra-section-reverse')),
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('reverse-sample-complete_yijiangnan')),
      );
      final candidate = tester.getSemantics(
        find.byKey(const Key('reverse-candidate-ci.yijiangnan.zhengti')),
      );
      expect(candidate.label, contains('得分'));
      expect(candidate.label, contains('韵位一致性'));
      expect(find.bySemanticsLabel(RegExp('候选得分')), findsWidgets);

      await _tapVisible(tester, find.text('AI 助手').last);
      await tester.enterText(
        find.byKey(const Key('assistant-question-field')),
        '忆江南正体',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-ask-button')));
      await tester.pumpAndSettle();
      final evidenceCard = tester.getSemantics(
        find.byKey(const Key('assistant-example-0')),
      );
      expect(evidenceCard.label, contains('来源引用'));

      await _tapVisible(tester, find.text('设置').last);
      expect(
        find.byKey(const Key('settings-open-packages-button')),
        findsNothing,
      );
      handle.dispose();
    },
  );
}
