import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/spectra/spectra_page.dart';
import 'package:gelv_mobile/features/spectra/tone_pattern_text.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';

void _configureView(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<SpectraMockAdapter> _warmAdapter(WidgetTester tester) async {
  final adapter = SpectraMockAdapter();
  await tester.runAsync(adapter.loadAll);
  return adapter;
}

Future<void> _pumpSpectraPage(
  WidgetTester tester, {
  SpectraMockAdapter? adapter,
}) async {
  final resolved = adapter ?? await _warmAdapter(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SpectraPage(key: UniqueKey(), adapter: resolved),
      ),
    ),
  );
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });
  await tester.pumpAndSettle();
}

Future<void> _openSection(WidgetTester tester, String keyValue) async {
  final finder = find.byKey(Key(keyValue));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'searches and filters tunes, then opens detail and variant compare',
    (tester) async {
      _configureView(tester, const Size(1100, 1500));
      await _pumpSpectraPage(tester);

      expect(find.textContaining('查询词谱、近体格律'), findsNothing);
      expect(find.text('忆江南'), findsOneWidget);
      expect(
        find.byKey(const Key('spectrum-tune-ci.tune.yijiangnan')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('spectrum-search-field')),
        '不存在',
      );
      await tester.pump();
      expect(find.text('没有匹配的词牌'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('spectrum-search-field')),
        '',
      );
      await tester.pump();
      // 分类来自数据本身：夹具仅含“小令”，不再出现空数据的固定分类（中令/长调）。
      expect(find.byKey(const Key('spectrum-category-长调')), findsNothing);
      await tester.tap(find.byKey(const Key('spectrum-category-小令')));
      await tester.pump();
      expect(find.text('忆江南'), findsOneWidget);
      await tester.tap(find.byKey(const Key('spectrum-category-全部')));
      await tester.pump();

      expect(find.byKey(const Key('catalog-genre-qu')), findsNothing);
      expect(find.textContaining('曲谱不支持'), findsNothing);
      expect(
        find.byKey(const Key('unsupported-badge-qu-spectrum')),
        findsNothing,
      );
      expect(find.textContaining('来源 qinding_cipu'), findsNothing);

      await tester.tap(
        find.byKey(const Key('spectrum-tune-ci.tune.yijiangnan')),
      );
      await tester.pumpAndSettle();

      expect(find.text('忆江南 · 词谱详情'), findsOneWidget);
      expect(find.textContaining('钦定词谱'), findsWidgets);
      expect(find.text('变格对比'), findsOneWidget);
      expect(find.text('句数：5 → 10（+5）'), findsOneWidget);
      expect(find.text('字数：27 → 54（+27）'), findsOneWidget);
      expect(find.text('片数：1 → 2（+1）'), findsOneWidget);
      expect(find.text('句型相同'), findsWidgets);
      expect(find.text('仅对照有'), findsWidgets);

      await tester.tap(
        find.byKey(const Key('variant-view-ci.yijiangnan.youyiti_shuangdiao')),
      );
      await tester.pumpAndSettle();
      expect(find.text('第 10 句'), findsWidgets);
      final patterns = tester
          .widgetList<TonePatternText>(find.byType(TonePatternText))
          .toList();
      expect(patterns.any((widget) => widget.pattern == '平平仄'), isTrue);
    },
  );

  testWidgets(
    'views regulated verse patterns for five/seven, jueju/lvshi, ping/ze starts',
    (tester) async {
      _configureView(tester, const Size(1000, 1800));
      await _pumpSpectraPage(tester);

      expect(
        find.byKey(const Key('spectra-section-regulated')),
        findsOneWidget,
      );
      await _openSection(tester, 'spectra-section-regulated');

      expect(find.byKey(const Key('regulated-verse-section')), findsOneWidget);
      expect(find.text('五言绝句 · 平起 · 首句不入韵'), findsOneWidget);
      expect(find.byKey(const Key('regulated-pattern-line-4')), findsOneWidget);
      expect(find.byKey(const Key('regulated-pattern-line-5')), findsNothing);
      expect(
        tester
            .widget<TonePatternText>(
              find.byKey(const Key('regulated-pattern-line-1')),
            )
            .pattern,
        '平平平仄仄',
      );

      await tester.tap(find.byKey(const Key('regulated-length-seven')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('regulated-form-lvshi')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('regulated-start-zeqi')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('regulated-rhyme-yes')));
      await tester.pump();

      expect(find.text('七言律诗 · 仄起 · 首句入韵'), findsOneWidget);
      expect(find.byKey(const Key('regulated-pattern-line-8')), findsOneWidget);
      expect(find.byKey(const Key('regulated-pattern-line-9')), findsNothing);
      expect(
        tester
            .widget<TonePatternText>(
              find.byKey(const Key('regulated-pattern-line-1')),
            )
            .pattern,
        '仄仄平平仄仄平',
      );
      expect(
        tester
            .widget<TonePatternText>(
              find.byKey(const Key('regulated-pattern-line-5')),
            )
            .pattern,
        '仄仄平平平仄仄',
      );
    },
  );

  testWidgets('queries rhyme groups by character and filters tones', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1400));
    await _pumpSpectraPage(tester);

    await _openSection(tester, 'spectra-section-rhymes');
    await tester.enterText(find.byKey(const Key('rhyme-char-search')), '看');
    await tester.pump();

    expect(find.text('“看”的韵部查询结果：2 个'), findsOneWidget);
    expect(find.text('上平十四寒'), findsOneWidget);
    expect(find.text('去声十五翰'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rhyme-result-5')));
    await tester.pump();
    expect(find.byKey(const Key('rhyme-group-detail')), findsOneWidget);
    expect(find.text('上平十四寒 · 平声'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('rhyme-char-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('rhyme-tone-入')));
    await tester.pump();
    expect(find.text('入声一屋'), findsOneWidget);
    expect(find.text('上平十四寒'), findsNothing);
  });

  testWidgets(
    'shows scored reverse candidates, fragment notes, and no-match state',
    (tester) async {
      _configureView(tester, const Size(1100, 1800));
      await _pumpSpectraPage(tester);

      await _openSection(tester, 'spectra-section-reverse');
      await tester.tap(
        find.byKey(const Key('reverse-sample-complete_yijiangnan')),
      );
      await tester.pump();

      expect(find.text('得分 100.0%'), findsOneWidget);
      expect(find.text('得分 80.0%'), findsOneWidget);
      expect(find.textContaining('未按满足计分'), findsOneWidget);
      final standardTop = tester
          .getTopLeft(
            find.byKey(const Key('reverse-candidate-ci.yijiangnan.zhengti')),
          )
          .dy;
      final variantTop = tester
          .getTopLeft(
            find.byKey(
              const Key('reverse-candidate-ci.yijiangnan.youyiti_shuangdiao'),
            ),
          )
          .dy;
      expect(standardTop, lessThan(variantTop));

      await tester.tap(
        find.byKey(const Key('reverse-sample-fragment_jiangnanhao')),
      );
      await tester.pump();
      expect(find.text('得分 54.4%'), findsOneWidget);
      expect(find.text('得分 43.5%'), findsOneWidget);
      expect(find.textContaining('缺失 9 句未按满足计分'), findsOneWidget);
      expect(find.text('韵位一致性：证据不足'), findsNWidgets(2));

      await tester.enterText(
        find.byKey(const Key('reverse-input-field')),
        '不存在的句子',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('reverse-run-button')));
      await tester.pump();
      expect(find.text('未找到对应示例'), findsOneWidget);
    },
  );

  testWidgets('converts script with OpenCC source details and phrase context', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1800));
    await _pumpSpectraPage(tester);

    await _openSection(tester, 'spectra-section-script');
    expect(find.textContaining('OpenCC 官方简繁词典'), findsNothing);

    await tester.tap(find.byKey(const Key('script-example-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('script-convert-button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('差异 22 处'), findsOneWidget);
    expect(find.text('国 → 國'), findsNWidgets(2));
    expect(find.textContaining('来源：opencc @ ver.1.4.2'), findsWidgets);
    expect(find.textContaining('仅作用于当前转换副本'), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('script-direction-t2s')));
    await tester.tap(find.byKey(const Key('script-direction-t2s')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('script-input-field')), '國風詩詞');
    await tester.pump();
    await tester.tap(find.byKey(const Key('script-convert-button')));
    await tester.pumpAndSettle();
    expect(find.text('國 → 国'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('script-direction-s2t')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('script-input-field')),
      '头发发展，皇后后面，软件鼠标',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('script-convert-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('结果：頭髮發展，皇后後面，軟件鼠標'), findsOneWidget);
    expect(find.text('头发 → 頭髮'), findsWidgets);
  });

  testWidgets('renders loading and recoverable error states', (tester) async {
    _configureView(tester, const Size(1000, 1000));

    final delayed = SpectraMockAdapter(
      loadDelay: const Duration(milliseconds: 300),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpectraPage(adapter: delayed)),
      ),
    );
    await tester.pump();
    expect(find.text('正在载入谱韵数据'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('忆江南'), findsOneWidget);

    await _pumpSpectraPage(
      tester,
      adapter: SpectraMockAdapter(simulateFailure: true),
    );
    expect(find.text('谱韵数据载入失败'), findsOneWidget);
    expect(find.textContaining('模拟谱韵数据加载失败'), findsOneWidget);
  });
}
