import 'secure_key_store.dart';

/// 失败关闭实现：平台没有受支持的安全存储后端时使用。
class UnavailableSecureStore implements SecureKeyStore {
  const UnavailableSecureStore({
    this.platform = 'unknown',
    this.reason = '当前平台没有可用的系统安全存储后端。',
  });

  final String platform;
  final String reason;

  Never _unavailable(String operation) {
    throw SecureStoreUnavailableException(operation: operation);
  }

  @override
  Future<void> write(String secret) async => _unavailable('write');

  @override
  Future<void> delete() async => _unavailable('delete');

  @override
  Future<bool> exists() async => _unavailable('exists');

  @override
  Future<String?> fingerprint() async => _unavailable('fingerprint');

  @override
  Future<SecureStoreBackendInfo> backendInfo() async =>
      _unavailable('backendInfo');

  @override
  Future<bool> verify(bool Function(String secret) validator) async =>
      _unavailable('verify');

  @override
  Future<String> redact(String text) async => _unavailable('redact');

  @override
  Future<bool> containsSecret(String text) async =>
      _unavailable('containsSecret');

  @override
  String toString() {
    return 'UnavailableSecureStore(platform: $platform, reason: $reason)';
  }
}
