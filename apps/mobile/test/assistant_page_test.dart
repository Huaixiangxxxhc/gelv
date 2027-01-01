import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/app.dart';
import 'package:gelv_mobile/features/assistant/assistant_page.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/spectra/tone_pattern_text.dart';
import 'package:gelv_mobile/mock/mock_assistant_adapter.dart';
import 'package:gelv_mobile/theme/app_theme.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void _configureView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1000, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<MockAssistantAdapter> _warmAdapter(WidgetTester tester) async {
  final adapter = MockAssistantAdapter();
  await tester.runAsync(() async {
    await adapter.ask(question: '忆江南正体');
  });
  return adapter;
}

Future<void> _pumpAssistantPage(
  WidgetTester tester, {
  bool withKey = true,
}) async {
  final adapter = await _warmAdapter(tester);
  final store = ApiKeyStore(InMemorySecureStore());
  if (withKey) {
    await store.saveKey('memory-only-key-123');
  }
  await tester.pumpWidget(GelvApp(keyStore: store, assistantAdapter: adapter));
  await tester.pumpAndSettle();
  await tester.tap(find.text('AI 助手').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('degrades without key and contains no test-only controls', (
    tester,
  ) async {
    _configureView(tester);
    await _pumpAssistantPage(tester, withKey: false);

    expect(find.text('AI 助手已降级'), findsOneWidget);
    expect(find.byKey(const Key('assistant-question-field')), findsNothing);
    expect(find.byKey(const Key('mock-key-switch')), findsNothing);
    expect(find.byKey(const Key('assistant-simulate-delay')), findsNothing);
    expect(find.byKey(const Key('assistant-simulate-failure')), findsNothing);
    expect(find.byKey(const Key('assistant-scenario-grounded')), findsNothing);
    expect(find.textContaining('模拟'), findsNothing);
  });

  testWidgets('RAG ask renders grounded answer and collapsible thinking', (
    tester,
  ) async {
    _configureView(tester);
    await _pumpAssistantPage(tester);

    expect(find.byKey(const Key('assistant-question-field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('assistant-question-field')),
      '忆江南正体',
    );
    await tester.tap(find.byKey(const Key('assistant-ask-button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('离线演示检索'), findsOneWidget);
    expect(find.byKey(const Key('assistant-example-0')), findsOneWidget);
    expect(find.byKey(const Key('assistant-example-2')), findsOneWidget);
    expect(find.textContaining('response_id'), findsNothing);
    expect(find.textContaining('grounding'), findsNothing);
    expect(find.textContaining('instruction_isolation'), findsNothing);
    expect(find.textContaining('source_id'), findsNothing);
    expect(find.textContaining('不可信外部证据'), findsNothing);
    expect(find.textContaining('3–5 条有出处用例'), findsNothing);
    expect(find.textContaining('提示注入隔离规则'), findsNothing);
    expect(find.textContaining('API Key 仅保存在系统安全存储'), findsNothing);
    expect(find.textContaining('基于 RAG 提问'), findsNothing);
    expect(find.byKey(const Key('assistant-thinking-panel')), findsOneWidget);
    expect(find.byKey(const Key('assistant-thinking-step-0')), findsNothing);
    await tester.tap(find.byKey(const Key('assistant-thinking-panel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('assistant-thinking-step-0')), findsOneWidget);
    expect(find.textContaining('检索内置词谱与韵表语料'), findsOneWidget);
  });

  testWidgets('meter proofreading renders pattern/text comparison lines', (
    tester,
  ) async {
    _configureView(tester);
    await _pumpAssistantPage(tester);

    await tester.enterText(
      find.byKey(const Key('assistant-question-field')),
      '请校对格律：江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？',
    );
    await tester.tap(find.byKey(const Key('assistant-ask-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('assistant-verification-panel')),
      findsOneWidget,
    );
    expect(find.textContaining('格律逐字对照 · 忆江南·正体'), findsOneWidget);
    expect(
      find.byKey(const Key('assistant-verification-pattern-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('assistant-verification-text-1')),
      findsOneWidget,
    );
    final firstPattern = tester.widget<TonePatternText>(
      find.byKey(const Key('assistant-verification-pattern-1')),
    );
    expect(firstPattern.pattern, '平中仄');
    expect(find.text('江南好'), findsWidgets);
    expect(
      find.byKey(const Key('assistant-verification-pattern-5')),
      findsOneWidget,
    );
  });

  testWidgets('meter proofreading shows rhyme groups and polyphone hints', (
    tester,
  ) async {
    _configureView(tester);
    await _pumpAssistantPage(tester);

    await tester.enterText(
      find.byKey(const Key('assistant-question-field')),
      '请校对格律：孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。',
    );
    await tester.tap(find.byKey(const Key('assistant-ask-button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('assistant-verification-rhyme-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('assistant-verification-rhyme-4')),
      findsOneWidget,
    );
    expect(find.text('韵脚：寒 · 上平十四寒'), findsOneWidget);
    expect(find.text('韵脚：看 · 上平十四寒 / 去声十五翰'), findsOneWidget);
    expect(find.text('多音字提示'), findsOneWidget);
    expect(find.textContaining('韵脚“看”（第 4 句第 5 字）是多音字，请自行核查'), findsOneWidget);
    expect(find.textContaining('平声（上平十四寒）'), findsOneWidget);
    expect(find.textContaining('仄声（去声十五翰）'), findsOneWidget);
    expect(
      find.byKey(const Key('assistant-verification-polyphone-0')),
      findsOneWidget,
    );
  });

  testWidgets('production key card manages settings and has no mock controls', (
    tester,
  ) async {
    _configureView(tester);
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey('memory-only-key-123');
    final adapter = await _warmAdapter(tester);
    var openedSettings = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AssistantPage(
            keyStore: keyStore,
            adapter: adapter,
            demoMode: false,
            onOpenSettings: () => openedSettings = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('mock-key-switch')), findsNothing);
    expect(find.byKey(const Key('assistant-scenario-grounded')), findsNothing);
    expect(find.byKey(const Key('assistant-simulate-failure')), findsNothing);
    expect(find.text('已配置 API Key'), findsOneWidget);
    expect(find.byKey(const Key('assistant-question-field')), findsOneWidget);
    expect(find.byKey(const Key('assistant-response')), findsNothing);
    expect(find.text('支持的功能：格律校验，诗词/典故/韵表/词谱检索'), findsOneWidget);
    expect(find.textContaining('可提问诗词格律、词谱、韵部或典故'), findsNothing);

    await tester.tap(find.byKey(const Key('assistant-manage-key-button')));
    await tester.pump();
    expect(openedSettings, isTrue);
  });
}
