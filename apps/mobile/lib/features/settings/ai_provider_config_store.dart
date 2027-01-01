import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/app_config.dart';

/// 非敏感模型服务配置（API Base URL 与模型名）。API Key 仍单独进入系统安全存储。
class AiProviderConfig {
  const AiProviderConfig({this.baseUrl = '', this.model = ''});

  factory AiProviderConfig.fromJson(Map<String, dynamic> json) {
    return AiProviderConfig(
      baseUrl: json['base_url'] is String ? json['base_url'] as String : '',
      model: json['model'] is String ? json['model'] as String : '',
    );
  }

  final String baseUrl;
  final String model;

  String get effectiveBaseUrl =>
      baseUrl.trim().isEmpty ? AppConfig.aiBaseUrl : baseUrl.trim();

  String get effectiveModel =>
      model.trim().isEmpty ? AppConfig.aiModel : model.trim();

  Map<String, dynamic> toJson() => {
    'base_url': baseUrl.trim(),
    'model': model.trim(),
  };
}

/// 使用应用支持目录保存非敏感服务配置；测试或平台插件不可用时回退到进程内缓存。
class AiProviderConfigStore {
  AiProviderConfigStore({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  AiProviderConfigStore.inMemory([AiProviderConfig? initial])
    : _directoryProvider = null,
      _cache = initial;

  final Future<Directory> Function()? _directoryProvider;
  AiProviderConfig? _cache;

  Future<File> _configFile() async {
    final directory = await _directoryProvider!();
    return File(
      '${directory.path}${Platform.pathSeparator}ai_provider_config.json',
    );
  }

  Future<AiProviderConfig> load() async {
    final cached = _cache;
    if (cached != null) {
      return cached;
    }
    if (_directoryProvider == null) {
      const config = AiProviderConfig();
      _cache = config;
      return config;
    }
    try {
      final file = await _configFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, dynamic>) {
          final config = AiProviderConfig.fromJson(decoded);
          _cache = config;
          return config;
        }
      }
    } catch (_) {
      // 平台存储不可用时保持内存配置，不阻断设置页与本地能力。
    }
    const config = AiProviderConfig();
    _cache = config;
    return config;
  }

  Future<void> save(AiProviderConfig config) async {
    _cache = config;
    final directoryProvider = _directoryProvider;
    if (directoryProvider == null) {
      return;
    }
    try {
      final directory = await directoryProvider();
      final file = File(
        '${directory.path}${Platform.pathSeparator}ai_provider_config.json',
      );
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } catch (_) {
      // 非敏感配置写入失败时仍保留当前会话内存值。
    }
  }
}
