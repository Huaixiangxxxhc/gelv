import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/app.dart';
import 'package:gelv_mobile/core/validation_adapter.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/models/validation_report.dart';
import 'package:gelv_mobile/services/share_service.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void _configureView(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpValidationPage(
  WidgetTester tester, {
  RecordingShareService? shareService,
  ValidationAdapter? validationAdapter,
}) async {
  final adapter = validationAdapter ?? await _warmValidationAdapter(tester);
  await tester.pumpWidget(
    GelvApp(
      validationAdapter: adapter,
      keyStore: ApiKeyStore(InMemorySecureStore()),
      shareService: shareService ?? RecordingShareService(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<MockValidationAdapter> _warmValidationAdapter(
  WidgetTester tester,
) async {
  final adapter = MockValidationAdapter();
  await tester.runAsync(() async {
    for (final example in EngineSnapshotExample.values) {
      await adapter.loadSnapshotText(example);
    }
  });
  return adapter;
}

Future<void> _enterValidationText(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('validation-text-field')), text);
  await tester.pump();
}

const _passJueju = '白日依山尽，黄河入海流。欲穷千里目，更上一层楼。';
const _failSanping = '春风入小楼，夜雨打红舟。举目望明月，夜雨连江清。';
const _pendingDuoyin = '孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。';

void main() {
  testWidgets('shows empty state, accepts input, and renders pass report', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1400));
    await _pumpValidationPage(tester);

    expect(find.text('尚未输入诗文'), findsOneWidget);
    expect(find.text('0 句 · 0 字'), findsOneWidget);
    expect(find.byKey(const Key('fill-sample-button')), findsNothing);
    expect(find.byKey(const Key('example-pass_jueju')), findsNothing);
    expect(find.textContaining('真实引擎快照'), findsNothing);
    expect(find.byKey(const Key('validation-simulate-delay')), findsNothing);
    expect(find.byKey(const Key('validation-simulate-failure')), findsNothing);
    expect(find.textContaining('模拟'), findsNothing);
    expect(find.textContaining('矩阵 wave2-v1'), findsNothing);

    await _enterValidationText(tester, _passJueju);
    final textField = tester.widget<TextField>(
      find.byKey(const Key('validation-text-field')),
    );
    expect(textField.controller?.text, contains('白日依山尽'));
    expect(find.text('4 句 · 20 字'), findsOneWidget);

    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('validation-report-header')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('report-status-badge')),
        matching: find.text('通过'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('poetry-core @ fixture-2026-12-30'),
      findsOneWidget,
    );
    expect(find.text('报告解释'), findsOneWidget);
    expect(find.text('多音字候选'), findsOneWidget);
    expect(find.text('读音路径对比'), findsOneWidget);
    expect(find.text('数据版本与来源'), findsOneWidget);
    expect(find.textContaining('报告来自 7 份真实 Rust 引擎快照'), findsNothing);
  });

  testWidgets('renders fail issues and can filter by severity', (tester) async {
    _configureView(tester, const Size(1000, 1400));
    await _pumpValidationPage(tester);

    await _enterValidationText(tester, _failSanping);
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('report-status-badge')),
        matching: find.text('不通过'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('issue-iss_1')), findsOneWidget);
    expect(find.text('shi.fixed_tone'), findsWidgets);
    expect(find.text('全部 7'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('issue-filter-warning')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue-filter-warning')));
    await tester.pumpAndSettle();
    expect(find.text('当前筛选下没有问题。'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('issue-filter-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue-filter-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('issue-iss_1')), findsOneWidget);
  });

  testWidgets('shows pending polyphone detail and path comparison', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1800));
    await _pumpValidationPage(tester);

    await _enterValidationText(tester, _pendingDuoyin);
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('polyphone-hints')), findsOneWidget);
    expect(find.text('多音字提示'), findsOneWidget);
    expect(find.text('韵脚：寒 · 上平十四寒'), findsOneWidget);
    expect(find.text('韵脚：看 · 上平十四寒 / 去声十五翰'), findsOneWidget);
    expect(find.textContaining('韵脚“看”（第 4 句第 5 字）是多音字，请自行核查'), findsOneWidget);
    expect(find.textContaining('kān（平声，上平十四寒）'), findsOneWidget);
    expect(find.textContaining('kàn（仄声，去声十五翰）'), findsOneWidget);

    expect(find.textContaining('读音路径（合律）'), findsOneWidget);
    expect(find.textContaining('读音路径（出律）'), findsOneWidget);
    expect(find.text('得分 100%'), findsOneWidget);
    expect(find.text('得分 67%'), findsOneWidget);
    expect(find.textContaining('违规 0 条'), findsOneWidget);
    expect(find.textContaining('违规 3 条'), findsOneWidget);

    final pendingChar = find.byKey(const Key('char-tile-4-4'));
    await tester.ensureVisible(pendingChar);
    await tester.pumpAndSettle();
    await tester.tap(pendingChar);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('char-detail-panel')), findsOneWidget);
    expect(find.text('拼音：kān / kàn'), findsOneWidget);
    expect(find.byKey(const Key('char-candidate-kān')), findsOneWidget);
    expect(find.byKey(const Key('char-candidate-kàn')), findsOneWidget);
    expect(find.textContaining('上平十四寒'), findsWidgets);
    expect(find.textContaining('去声十五翰'), findsWidgets);
    expect(find.textContaining('ping_shui_106'), findsWidgets);
    expect(find.textContaining('85%'), findsWidgets);
    expect(find.textContaining('95%'), findsWidgets);
    expect(find.text('2 个候选'), findsOneWidget);
  });

  testWidgets('filters pending issues and locates the matching character', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1800));
    await _pumpValidationPage(tester);

    await _enterValidationText(tester, _pendingDuoyin);
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('issue-filter-warning')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue-filter-warning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('issue-iss_1')), findsOneWidget);
    expect(find.byKey(const Key('issue-iss_2')), findsOneWidget);
    expect(find.byKey(const Key('issue-iss_3')), findsNothing);
    expect(find.byKey(const Key('issue-iss_4')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('issue-iss_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue-iss_2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('char-detail-panel')), findsOneWidget);
    expect(find.text('第 4 句第 5 字“看”'), findsOneWidget);
  });

  testWidgets('applies strictness choice and supports multiline input stats', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1400));
    await _pumpValidationPage(tester);

    await tester.enterText(
      find.byKey(const Key('validation-text-field')),
      '白日依山尽\n黄河入海流\n欲穷千里目\n更上一层楼',
    );
    await tester.pump();
    expect(find.text('4 句 · 20 字'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-loose')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('validation-report-header')),
        matching: find.text('严格度：宽松'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows explicit no-match state without fabricating a result', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1200));
    await _pumpValidationPage(tester);

    await tester.enterText(
      find.byKey(const Key('validation-text-field')),
      '此文本不属于任何内置真实引擎快照',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    expect(find.text('未匹配到校验结果'), findsOneWidget);
    expect(find.textContaining('未匹配到已内置的校验快照'), findsOneWidget);
    expect(find.byKey(const Key('validation-report-header')), findsNothing);
  });

  testWidgets(
    'does not expose simulation controls and uses default adapter path',
    (tester) async {
      _configureView(tester, const Size(1000, 1200));
      final delegate = await _warmValidationAdapter(tester);
      final adapter = _ControlledValidationAdapter(delegate);
      await _pumpValidationPage(tester, validationAdapter: adapter);

      expect(find.byKey(const Key('validation-simulate-delay')), findsNothing);
      expect(
        find.byKey(const Key('validation-simulate-failure')),
        findsNothing,
      );
      expect(find.textContaining('模拟加载'), findsNothing);
      expect(find.textContaining('模拟失败'), findsNothing);

      await _enterValidationText(tester, _passJueju);
      await tester.tap(find.byKey(const Key('validate-submit-button')));
      await tester.pumpAndSettle();

      expect(adapter.lastSimulateDelay, isFalse);
      expect(adapter.lastSimulateFailure, isFalse);
      expect(adapter.lastGenre, Genre.shi);
      expect(find.byKey(const Key('validation-report-header')), findsOneWidget);
    },
  );

  testWidgets('lets the user choose shi or ci and passes the selected genre', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1200));
    final delegate = await _warmValidationAdapter(tester);
    final adapter = _ControlledValidationAdapter(delegate);
    await _pumpValidationPage(tester, validationAdapter: adapter);

    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('genre-shi'))).selected,
      isTrue,
    );
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('genre-ci'))).selected,
      isFalse,
    );
    expect(find.text('按五/七言绝句、律诗的近体格律判断。'), findsOneWidget);

    await tester.tap(find.byKey(const Key('genre-ci')));
    await tester.pump();
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('genre-ci'))).selected,
      isTrue,
    );
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('genre-shi'))).selected,
      isFalse,
    );
    expect(find.text('按内置词谱逐句匹配词牌、格体、平仄与韵位。'), findsOneWidget);

    await _enterValidationText(tester, '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？');
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();
    expect(adapter.lastGenre, Genre.ci);
  });

  testWidgets(
    'shows loading and recoverable error states from adapter failure',
    (tester) async {
      _configureView(tester, const Size(1000, 1200));
      final delegate = await _warmValidationAdapter(tester);
      final adapter = _ControlledValidationAdapter(
        delegate,
        delay: const Duration(milliseconds: 300),
        forceFailure: true,
      );
      await _pumpValidationPage(tester, validationAdapter: adapter);

      await _enterValidationText(tester, _passJueju);
      await tester.tap(find.byKey(const Key('validate-submit-button')));
      await tester.pump();
      expect(find.text('正在校验'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();

      expect(adapter.lastSimulateDelay, isFalse);
      expect(adapter.lastSimulateFailure, isFalse);
      expect(find.text('校验未完成'), findsOneWidget);
      expect(find.textContaining('校验服务暂时不可用'), findsOneWidget);
    },
  );

  testWidgets('exports JSON/TXT and shares the redacted export text', (
    tester,
  ) async {
    _configureView(tester, const Size(1000, 1600));
    final shareService = RecordingShareService();
    await _pumpValidationPage(tester, shareService: shareService);
    await _enterValidationText(tester, _passJueju);
    await tester.tap(find.byKey(const Key('validate-submit-button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('export-report-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export-report-button')));
    await tester.pumpAndSettle();
    var preview = tester
        .widget<SelectableText>(find.byKey(const Key('report-export-preview')))
        .data!;
    expect(preview, contains('"schema_version"'));
    expect(preview, contains('"dataset_version"'));

    await tester.tap(find.byKey(const Key('export-format-txt')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('export-report-button')));
    await tester.pumpAndSettle();
    preview = tester
        .widget<SelectableText>(find.byKey(const Key('report-export-preview')))
        .data!;
    expect(preview, contains('格律校验报告'));

    await tester.tap(find.byKey(const Key('share-report-button')));
    await tester.pumpAndSettle();
    preview = tester
        .widget<SelectableText>(find.byKey(const Key('report-export-preview')))
        .data!;
    expect(shareService.lastText, preview);
    expect(shareService.lastSubject, contains('格律校验报告'));
  });
}

class _ControlledValidationAdapter implements ValidationAdapter {
  _ControlledValidationAdapter(
    this._delegate, {
    this.delay = Duration.zero,
    this.forceFailure = false,
  });

  final MockValidationAdapter _delegate;
  final Duration delay;
  final bool forceFailure;
  bool? lastSimulateDelay;
  bool? lastSimulateFailure;
  Genre? lastGenre;

  @override
  bool get isMock => false;

  @override
  String debugLabel() => 'controlled_test';

  @override
  Future<String> loadExampleText(EngineSnapshotExample example) {
    return _delegate.loadExampleText(example);
  }

  @override
  Future<ValidationReport> validate({
    required String text,
    required ValidationProfile profile,
    Genre genre = Genre.auto,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    lastSimulateDelay = simulateDelay;
    lastSimulateFailure = simulateFailure;
    lastGenre = genre;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (forceFailure) {
      throw const FormatException('校验服务暂时不可用，请稍后重试。');
    }
    return _delegate.validate(
      text: text,
      profile: profile,
      genre: genre,
      simulateDelay: simulateDelay,
      simulateFailure: simulateFailure,
    );
  }

  @override
  void dispose() {
    _delegate.dispose();
  }
}
