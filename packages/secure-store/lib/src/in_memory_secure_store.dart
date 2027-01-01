import 'secret_fingerprint.dart';
import 'secret_redactor.dart';
import 'secure_key_store.dart';

/// 仅用于测试的内存实现，不是生产安全存储。
class InMemorySecureStore implements SecureKeyStore {
  static const bool _isProduction = bool.fromEnvironment('GELV_PRODUCTION');

  /// 仅由测试入口显式打开；生产构建不得设置。
  static bool allowInMemoryForTests = false;

  InMemorySecureStore() {
    if (_isProduction && !allowInMemoryForTests) {
      throw StateError('InMemorySecureStore 在生产模式禁用，仅供测试注入。');
    }
  }

  String? _secret;

  @override
  Future<void> write(String secret) async {
    if (secret.trim().isEmpty) {
      throw ArgumentError('密钥不能为空');
    }
    _secret = secret;
  }

  @override
  Future<void> delete() async {
    _secret = null;
  }

  @override
  Future<bool> exists() async {
    return _secret != null && _secret!.isNotEmpty;
  }

  @override
  Future<String?> fingerprint() async {
    final secret = _secret;
    if (secret == null || secret.isEmpty) {
      return null;
    }
    return SecretFingerprint.sha256Prefix(secret);
  }

  @override
  Future<SecureStoreBackendInfo> backendInfo() async {
    return const SecureStoreBackendInfo(
      backendId: 'in_memory_test',
      displayName: 'InMemorySecureStore（仅测试，非生产）',
      platform: 'test',
      isAvailable: true,
    );
  }

  @override
  Future<bool> verify(bool Function(String secret) validator) async {
    final secret = _secret;
    if (secret == null || secret.isEmpty) {
      return false;
    }
    try {
      return validator(secret);
    } catch (_) {
      throw const SecureStoreOperationException(operation: 'verify');
    }
  }

  @override
  Future<String> redact(String text) async {
    final secret = _secret;
    if (secret == null || secret.isEmpty) {
      return text;
    }
    return const SecretRedactor().redact(text, [secret]);
  }

  @override
  Future<bool> containsSecret(String text) async {
    final secret = _secret;
    if (secret == null || secret.isEmpty) {
      return false;
    }
    return const SecretRedactor().containsSecret(text, [secret]);
  }

  @override
  String toString() {
    return 'InMemorySecureStore(testOnly: true, configured: ${_secret != null})';
  }
}
