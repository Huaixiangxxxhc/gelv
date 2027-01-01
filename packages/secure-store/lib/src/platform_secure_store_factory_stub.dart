import 'secure_key_store.dart';
import 'unavailable_secure_store.dart';

SecureKeyStore createPlatformSecureStore({
  String keyId = 'gelv.byok.api_key.v1',
}) {
  return const UnavailableSecureStore(
    platform: 'web',
    reason: 'Web 不使用平台安全存储。',
  );
}
