import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/app_config.dart';
import 'package:gelv_mobile/features/settings/ai_provider_config_store.dart';

void main() {
  test('persists base URL and model in support directory', () async {
    final dir = await Directory.systemTemp.createTemp('gelv-ai-config-');
    addTearDown(() => dir.delete(recursive: true));
    final store = AiProviderConfigStore(directoryProvider: () async => dir);

    final defaults = await store.load();
    expect(defaults.baseUrl, isEmpty);
    expect(defaults.model, isEmpty);
    expect(defaults.effectiveBaseUrl, AppConfig.aiBaseUrl);
    expect(defaults.effectiveModel, AppConfig.aiModel);

    await store.save(
      const AiProviderConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-chat',
      ),
    );
    final reloaded = await AiProviderConfigStore(
      directoryProvider: () async => dir,
    ).load();
    expect(reloaded.baseUrl, 'https://api.deepseek.com/v1');
    expect(reloaded.model, 'deepseek-chat');
    expect(reloaded.effectiveBaseUrl, 'https://api.deepseek.com/v1');
    expect(reloaded.effectiveModel, 'deepseek-chat');
  });
}
