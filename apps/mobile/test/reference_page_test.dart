import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/reference/reference_page.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';

void _configureView(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<ReferenceMockAdapter> _warmAdapter(WidgetTester tester) async {
  final adapter = ReferenceMockAdapter();
  await tester.runAsync(adapter.loadAll);
  return adapter;
}

Future<void> _pumpReferencePage(
  WidgetTester tester, {
  ReferenceMockAdapter? adapter,
}) async {
  final resolved = adapter ?? await _warmAdapter(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReferencePage(key: UniqueKey(), adapter: resolved),
      ),
    ),
  );
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'searches merged poetry and shows both source versions in detail',
    (tester) async {
      _configureView(tester, const Size(1000, 1400));
      await _pumpReferencePage(tester);

      expect(find.textContaining('检索诗词作品与典故'), findsNothing);
      expect(find.textContaining('shici_puppylab'), findsNothing);
      expect(
        find.byKey(const Key('poetry-work-work_d824853a900403d7160c')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('poetry-work-work_33a9418d28fca58bade9')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('poetry-source-全部')), findsOneWidget);
      expect(
        find.byKey(const Key('poetry-source-shici_puppylab')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('poetry-source-chinese_poetry')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('poetry-search-field')),
        '王维',
      );
      await tester.pump();
      expect(
        find.byKey(const Key('poetry-work-work_33a9418d28fca58bade9')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('poetry-work-work_d824853a900403d7160c')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('poetry-search-field')),
        '不存在的作品',
      );
      await tester.pump();
      expect(find.text('没有匹配的诗词作品'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('poetry-search-field')), '');
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('poetry-work-work_d824853a900403d7160c')),
      );
      await tester.pumpAndSettle();

      expect(find.text('静夜思'), findsWidgets);
      expect(
        find.byKey(const Key('poetry-version-shici_puppylab')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('poetry-version-chinese_poetry')),
        findsOneWidget,
      );
      expect(
        find.textContaining('来源记录：poem_1fe5032f9791f4934819'),
        findsOneWidget,
      );
      expect(find.textContaining('许可：Apache-2.0'), findsOneWidget);
      expect(find.textContaining('许可：MIT'), findsOneWidget);
      expect(find.text('审核：pending'), findsNWidgets(2));
    },
  );

  testWidgets('removes dictionary while keeping allusion search restored', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1200));
    await _pumpReferencePage(tester);

    expect(find.byKey(const Key('reference-section-lexicon')), findsNothing);
    expect(find.byKey(const Key('reference-section-allusion')), findsOneWidget);
    expect(find.byKey(const Key('lexicon-results-list')), findsNothing);
    expect(find.textContaining('词典'), findsNothing);

    await tester.tap(find.byKey(const Key('reference-section-allusion')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reference-search-field')), findsOneWidget);
    expect(find.byKey(const Key('allusion-results-list')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('reference-search-field')),
      '破釜沉舟',
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('allusion-allusion:all_1ef0b93d147930e5a807')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('allusion-detail')), findsOneWidget);
    expect(find.textContaining('项羽渡河后沉船破釜'), findsOneWidget);
    expect(find.textContaining('人物：项羽'), findsOneWidget);
    expect(find.textContaining('来源：zh_wikisource'), findsWidgets);
  });

  testWidgets('renders no-result, loading, and error states', (tester) async {
    _configureView(tester, const Size(1000, 1200));
    await _pumpReferencePage(tester);

    await tester.enterText(
      find.byKey(const Key('poetry-search-field')),
      '绝不存在',
    );
    await tester.pump();
    expect(find.text('没有匹配的诗词作品'), findsOneWidget);

    final delayed = ReferenceMockAdapter(
      loadDelay: const Duration(milliseconds: 300),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ReferencePage(adapter: delayed)),
      ),
    );
    await tester.pump();
    expect(find.text('正在载入资料库'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('静夜思 · 李白'), findsOneWidget);

    await _pumpReferencePage(
      tester,
      adapter: ReferenceMockAdapter(simulateFailure: true),
    );
    expect(find.text('资料库载入失败'), findsOneWidget);
    expect(find.textContaining('模拟资料库加载失败'), findsOneWidget);
  });
}
