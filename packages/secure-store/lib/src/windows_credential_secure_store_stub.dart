import 'secure_key_store.dart';

class WindowsCredentialSecureStore implements SecureKeyStore {
  const WindowsCredentialSecureStore({
    this.keyId = 'gelv.byok.api_key.v1',
  });

  final String keyId;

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
    return 'WindowsCredentialSecureStore(unavailableOnThisPlatform: true)';
  }
}
