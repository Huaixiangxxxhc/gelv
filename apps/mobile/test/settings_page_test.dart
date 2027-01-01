import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/app.dart';
import 'package:gelv_mobile/features/settings/ai_provider_config_store.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  testWidgets('saves a masked key, verifies, and deletes it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const secret = 'memory-only-input';
    final store = ApiKeyStore(InMemorySecureStore());
    await tester.pumpWidget(GelvApp(keyStore: store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-key-field')), findsOneWidget);
    expect(find.byKey(const Key('settings-simulate-delay')), findsNothing);
    expect(find.byKey(const Key('settings-simulate-failure')), findsNothing);
    expect(find.textContaining('模拟验证'), findsNothing);

    await tester.enterText(find.byKey(const Key('settings-key-field')), secret);
    await tester.tap(find.byKey(const Key('settings-save-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-verify-button')), findsOneWidget);
    expect(find.textContaining('当前已配置：••••••••'), findsOneWidget);
    expect(find.textContaining('sha256:'), findsWidgets);
    expect(find.textContaining(secret), findsNothing);

    final exported = await store.redactForExport(
      '{"provider":"openai","credential":"$secret"}',
    );
    expect(exported, isNot(contains(secret)));
    expect(exported, contains('[REDACTED]'));
    expect(await store.containsSecretIn(exported), isFalse);

    await tester.tap(find.byKey(const Key('settings-verify-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('验证通过'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-delete-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-key-field')), findsOneWidget);
    expect(await store.hasKey(), isFalse);
  });

  testWidgets('fails closed when the secure-store channel is unavailable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = ApiKeyStore(
      MethodChannelSecureStore(
        channel: const MethodChannel('gelv/secure_store.test.app_missing'),
      ),
    );
    await tester.pumpWidget(GelvApp(keyStore: store));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    await tester.tap(find.text('设置').last);
    await tester.pump();

    expect(find.text('系统安全存储不可用'), findsOneWidget);
    expect(find.textContaining('失败关闭'), findsWidgets);
    expect(find.byKey(const Key('settings-key-field')), findsNothing);
  });

  testWidgets(
    'saves provider config and AI page sees newly saved key without restart',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final keyStore = ApiKeyStore(InMemorySecureStore());
      final configStore = AiProviderConfigStore.inMemory();

      await tester.pumpWidget(
        GelvApp(keyStore: keyStore, aiProviderConfigStore: configStore),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-open-packages-button')),
        findsNothing,
      );
      expect(find.text('离线数据包与导入导出'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('settings-base-url-field')),
        'https://api.deepseek.com/v1',
      );
      await tester.enterText(
        find.byKey(const Key('settings-model-field')),
        'deepseek-chat',
      );
      await tester.enterText(
        find.byKey(const Key('settings-key-field')),
        'sk-test-123456789',
      );
      await tester.tap(find.byKey(const Key('settings-save-button')));
      await tester.pumpAndSettle();

      final savedConfig = await configStore.load();
      expect(savedConfig.baseUrl, 'https://api.deepseek.com/v1');
      expect(savedConfig.model, 'deepseek-chat');
      expect(await keyStore.hasKey(), isTrue);

      expect(
        find.byKey(const Key('settings-save-provider-button')),
        findsOneWidget,
      );
      expect(find.textContaining('模拟验证'), findsNothing);
      expect(find.textContaining('https://api.deepseek.com/v1'), findsWidgets);
      await tester.enterText(
        find.byKey(const Key('settings-base-url-field')),
        'https://api.jiyuanlvdong.example/v1',
      );
      await tester.enterText(
        find.byKey(const Key('settings-model-field')),
        'custom-model',
      );
      await tester.tap(find.byKey(const Key('settings-save-provider-button')));
      await tester.pumpAndSettle();
      final updatedConfig = await configStore.load();
      expect(updatedConfig.baseUrl, 'https://api.jiyuanlvdong.example/v1');
      expect(updatedConfig.model, 'custom-model');

      await tester.tap(find.text('AI 助手').last);
      await tester.pumpAndSettle();
      expect(find.text('AI 助手已降级'), findsNothing);
      expect(find.byKey(const Key('assistant-question-field')), findsOneWidget);
    },
  );
}
