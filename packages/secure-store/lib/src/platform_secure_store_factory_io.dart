import 'dart:io';

import 'method_channel_secure_store.dart';
import 'secure_key_store.dart';
import 'unavailable_secure_store.dart';
import 'windows_credential_secure_store.dart';

SecureKeyStore createPlatformSecureStore({
  String keyId = 'gelv.byok.api_key.v1',
}) {
  if (Platform.isWindows) {
    return WindowsCredentialSecureStore(keyId: keyId);
  }
  if (Platform.isAndroid || Platform.isIOS) {
    return MethodChannelSecureStore(keyId: keyId);
  }
  return UnavailableSecureStore(
    platform: Platform.operatingSystem,
    reason: '当前平台安全存储尚未实现，已失败关闭。',
  );
}
