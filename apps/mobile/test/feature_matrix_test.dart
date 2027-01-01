import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/feature_matrix.dart';
import 'package:gelv_mobile/features/assistant/assistant_page.dart';
import 'package:gelv_mobile/features/packages/local_works_store.dart';
import 'package:gelv_mobile/features/packages/package_manager.dart';
import 'package:gelv_mobile/features/packages/package_manager_page.dart';
import 'package:gelv_mobile/features/packages/works_export_service.dart';
import 'package:gelv_mobile/features/reference/reference_page.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/spectra/spectra_page.dart';
import 'package:gelv_mobile/features/validation/validation_page.dart';
import 'package:gelv_mobile/mock/mock_assistant_adapter.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';
import 'package:gelv_mobile/theme/app_theme.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void _configureView(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(1000, 1800),
}) async {
  _configureView(tester, size);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: page),
    ),
  );
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'asset matrix matches frozen release scope bytes and expected flags',
    () async {
      final matrix = await FeatureMatrix.load();
      final assetBytes = await File('assets/config/feature_matrix.json')
          .readAsBytes();
      final scopeBytes = await File('../../release/scope.json').readAsBytes();
      expect(assetBytes, orderedEquals(scopeBytes));

      expect(matrix.release, 'wave2-v1');
      expect(matrix.genre('qu').isUnsupported, isTrue);
      expect(matrix.genre('qu').isDisabled, isTrue);
      expect(matrix.genre('qu').ui, 'hidden');
      expect(matrix.genre('ci').showsExperimentalBadge, isTrue);
      expect(matrix.genre('duilian').showsExperimentalBadge, isTrue);
      for (final id in const [
        'spectra',
        'rhyme_table',
        'reverse_match',
        'poetry_library',
        'lexicon_allusion',
        'ai_assistant',
        'offline_packages',
      ]) {
        expect(matrix.feature(id).showsExperimentalBadge, isTrue, reason: id);
      }
      expect(matrix.feature('validation').showsExperimentalBadge, isFalse);
      expect(matrix.feature('export_share').showsExperimentalBadge, isFalse);
      expect(
        matrix.feature('script_conversion').showsExperimentalBadge,
        isFalse,
      );
      expect(matrix.feature('script_conversion').support, 'supported');
      expect(matrix.aiBoundaries.evidenceCountMin, 1);
      expect(matrix.aiBoundaries.evidenceCountMax, isNull);
    },
  );

  testWidgets('validation UI keeps shi/ci/duilian and removes qu and badges', (
    tester,
  ) async {
    final matrix = (await tester.runAsync(FeatureMatrix.load))!;
    final validation = MockValidationAdapter();
    await tester.runAsync(() async {
      for (final example in EngineSnapshotExample.values) {
        await validation.loadSnapshotText(example);
      }
    });
    await _pumpPage(
      tester,
      ValidationPage(adapter: validation, featureMatrix: matrix),
    );

    expect(find.byKey(const Key('genre-shi')), findsOneWidget);
    expect(find.byKey(const Key('genre-ci')), findsOneWidget);
    expect(find.byKey(const Key('genre-duilian')), findsNothing);
    expect(find.byKey(const Key('genre-qu-disabled')), findsNothing);
    expect(find.byKey(const Key('experimental-badge-ci')), findsNothing);
    expect(find.byKey(const Key('experimental-badge-duilian')), findsNothing);
    expect(find.byKey(const Key('unsupported-badge-qu')), findsNothing);
  });

  testWidgets('spectra UI removes button badges/qu and OpenCC notice', (
    tester,
  ) async {
    final matrix = (await tester.runAsync(FeatureMatrix.load))!;
    final spectra = SpectraMockAdapter();
    await tester.runAsync(spectra.loadAll);
    await _pumpPage(
      tester,
      SpectraPage(adapter: spectra, featureMatrix: matrix),
      size: const Size(1100, 2200),
    );

    for (final id in const [
      'spectra',
      'rhyme_table',
      'reverse_match',
      'script_conversion',
    ]) {
      expect(
        find.byKey(Key('experimental-badge-$id')),
        findsNothing,
        reason: id,
      );
    }
    expect(find.byKey(const Key('catalog-genre-qu')), findsNothing);
    expect(find.textContaining('曲谱不支持'), findsNothing);

    await tester.tap(find.byKey(const Key('spectra-section-script')));
    await tester.pumpAndSettle();
    expect(find.textContaining('OpenCC 官方简繁词典'), findsNothing);
  });

  testWidgets('reference UI removes experimental badges inside buttons', (
    tester,
  ) async {
    final matrix = (await tester.runAsync(FeatureMatrix.load))!;
    final reference = ReferenceMockAdapter();
    await tester.runAsync(reference.loadAll);
    await _pumpPage(
      tester,
      ReferencePage(adapter: reference, featureMatrix: matrix),
    );
    expect(
      find.byKey(const Key('experimental-badge-poetry_library')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('experimental-badge-lexicon_allusion')),
      findsNothing,
    );
  });

  testWidgets('assistant removes badge/blue notice while package keeps badge', (
    tester,
  ) async {
    final matrix = (await tester.runAsync(FeatureMatrix.load))!;
    final assistant = MockAssistantAdapter();
    await tester.runAsync(() async {
      await assistant.loadScenario(AssistantScenario.grounded);
    });
    await _pumpPage(
      tester,
      AssistantPage(
        keyStore: ApiKeyStore(InMemorySecureStore()),
        adapter: assistant,
        onOpenSettings: () {},
        featureMatrix: matrix,
      ),
    );
    expect(
      find.byKey(const Key('experimental-badge-ai_assistant')),
      findsNothing,
    );
    expect(find.textContaining('功能边界'), findsNothing);
    expect(find.textContaining('有出处用例限 3–5 条'), findsNothing);
    expect(find.textContaining('无来源内容不作为事实'), findsNothing);
    expect(find.textContaining('untrusted_external'), findsNothing);
    expect(find.textContaining('实验'), findsNothing);

    final manager = PackageManager();
    await tester.runAsync(manager.load);
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final worksStore = LocalWorksStore();
    await _pumpPage(
      tester,
      PackageManagerPage(
        manager: manager,
        worksStore: worksStore,
        exportService: WorksExportService(
          keyStore: keyStore,
          worksStore: worksStore,
        ),
        featureMatrix: matrix,
      ),
    );
    expect(
      find.byKey(const Key('experimental-badge-offline_packages')),
      findsOneWidget,
    );
  });
}
