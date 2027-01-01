class AppConfig {
  const AppConfig._();

  static const bool production = bool.fromEnvironment('GELV_PRODUCTION');
  static const bool useMock = bool.fromEnvironment(
    'GELV_USE_MOCK',
    defaultValue: !production,
  );
  static const String ffiLibPath = String.fromEnvironment('GELV_FFI_LIB');

  /// 在线资料数据服务基址（诗词库/词典/典故等由客户端联网拉取）。
  /// 默认指向 jsDelivr 上的公开在线数据包（单文件 JSON）；也可通过
  /// --dart-define=GELV_DATA_BASE_URL=https://<host>/<path> 覆盖为自建服务。
  /// 若地址以 `.json` 结尾则按单文件 bundle 读取；否则按四个 JSON 文件读取：
  /// records_poetry.json / records_lexicon.json / records_allusion.json / index_manifest.json。
  static const String dataBaseUrl = String.fromEnvironment(
    'GELV_DATA_BASE_URL',
    defaultValue: 'https://cdn.jsdelivr.net/gh/Huaixiangxxxhc/gelv-online-data@main/gelv-online-bundle.json',
  );

  /// AI 模型服务（OpenAI 兼容接口）基址与模型名，通过 dart-define 配置。
  static const String aiBaseUrlOverride = String.fromEnvironment(
    'GELV_AI_BASE_URL',
  );
  static const String aiBaseUrl = String.fromEnvironment(
    'GELV_AI_BASE_URL',
    defaultValue: 'https://api.openai.com/v1',
  );
  static const String aiModel = String.fromEnvironment(
    'GELV_AI_MODEL',
    defaultValue: 'gpt-4o-mini',
  );
}
