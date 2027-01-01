import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/app.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  final spectraAdapter = SpectraMockAdapter();
  await tester.runAsync(spectraAdapter.loadAll);
  await tester.pumpWidget(
    GelvApp(
      keyStore: ApiKeyStore(InMemorySecureStore()),
      spectraAdapter: spectraAdapter,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('switches between NavigationBar and NavigationRail at 840', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester);

    expect(find.byKey(const Key('primary-navigation-bar')), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('primary-navigation-rail')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('opens the spectra hub from primary navigation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester);

    await tester.tap(find.text('谱韵').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('spectra-section-catalogs')), findsOneWidget);
    expect(find.text('近体格律'), findsOneWidget);
    expect(find.text('韵表查询'), findsOneWidget);
    expect(find.text('逆配词谱'), findsOneWidget);
    expect(find.text('繁简转换'), findsOneWidget);
    expect(find.text('忆江南'), findsOneWidget);
    expect(
      find.byKey(const Key('spectrum-tune-ci.tune.yijiangnan')),
      findsOneWidget,
    );
  });
}
