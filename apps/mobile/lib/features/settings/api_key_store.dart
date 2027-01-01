import 'package:gelv_secure_store/gelv_secure_store.dart';

class ApiKeyValidationResult {
  const ApiKeyValidationResult._({
    required this.isValid,
    required this.message,
  });

  const ApiKeyValidationResult.valid()
    : this._(isValid: true, message: '格式校验通过');

  const ApiKeyValidationResult.invalid(String message)
    : this._(isValid: false, message: message);

  final bool isValid;
  final String message;
}

/// 围绕 SecureKeyStore 的 BYOK 薄封装。
///
/// 这里保留离线格式/长度校验，不联网、不记录、不向 UI 返回完整密钥。
class ApiKeyStore {
  ApiKeyStore(this._secureStore);

  final SecureKeyStore _secureStore;

  Future<bool> hasKey() => _secureStore.exists();

  Future<void> saveKey(String value) async {
    final validation = validate(value);
    if (!validation.isValid) {
      throw ArgumentError(validation.message);
    }
    await _secureStore.write(value);
  }

  Future<void> deleteKey() => _secureStore.delete();

  Future<String?> fingerprint() => _secureStore.fingerprint();

  Future<SecureStoreBackendInfo> backendInfo() => _secureStore.backendInfo();

  ApiKeyValidationResult validate(String value) {
    if (value.trim().isEmpty) {
      return const ApiKeyValidationResult.invalid('请输入 API Key');
    }
    if (value != value.trim()) {
      return const ApiKeyValidationResult.invalid('密钥首尾不得包含空白字符');
    }
    if (RegExp(r'[\r\n\t]').hasMatch(value)) {
      return const ApiKeyValidationResult.invalid('密钥不得包含换行或控制字符');
    }
    if (value.length < 8 || value.length > 512) {
      return const ApiKeyValidationResult.invalid('密钥长度应在 8 到 512 个字符之间');
    }
    return const ApiKeyValidationResult.valid();
  }

  Future<ApiKeyValidationResult> verifySavedKey() async {
    if (!await hasKey()) {
      return const ApiKeyValidationResult.invalid('尚未配置 API Key');
    }
    final valid = await _secureStore.verify(
      (secret) => validate(secret).isValid,
    );
    if (valid) {
      return const ApiKeyValidationResult.valid();
    }
    return const ApiKeyValidationResult.invalid('已保存密钥未通过格式校验');
  }

  Future<String> redactForExport(String text) => _secureStore.redact(text);

  Future<bool> containsSecretIn(String text) =>
      _secureStore.containsSecret(text);

  /// 仅供用户主动发起的模型请求使用：在受控回调内临时取出密钥，
  /// 不向 UI、日志或异常返回明文；回调结束后局部引用即释放。
  Future<T> withSecretForRequest<T>(
    Future<T> Function(String secret) action,
  ) async {
    String? captured;
    final ok = await _secureStore.verify((secret) {
      captured = secret;
      return true;
    });
    if (!ok || captured == null) {
      throw StateError('尚未配置 API Key 或安全存储校验失败。');
    }
    try {
      return await action(captured!);
    } finally {
      captured = null;
    }
  }
}
