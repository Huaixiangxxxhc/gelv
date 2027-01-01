import 'package:flutter/services.dart';

import 'secret_fingerprint.dart';
import 'secret_redactor.dart';
import 'secure_key_store.dart';

class MethodChannelSecureStore implements SecureKeyStore {
  MethodChannelSecureStore({
    MethodChannel? channel,
    this.keyId = defaultKeyId,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'gelv/secure_store';
  static const String defaultKeyId = 'gelv.byok.api_key.v1';

  final MethodChannel _channel;
  final String keyId;

  @override
  Future<void> write(String secret) async {
    if (secret.trim().isEmpty) {
      throw ArgumentError('密钥不能为空');
    }
    await _invoke<void>('write', {
      'keyId': keyId,
      'value': secret,
    });
  }

  @override
  Future<void> delete() async {
    await _invoke<void>('delete', {'keyId': keyId});
  }

  @override
  Future<bool> exists() async {
    final value = await _invoke<bool>('exists', {'keyId': keyId});
    return value ?? false;
  }

  @override
  Future<String?> fingerprint() async {
    final secret = await _readSecret();
    if (secret == null || secret.isEmpty) {
      return null;
    }
    return SecretFingerprint.sha256Prefix(secret);
  }

  @override
  Future<SecureStoreBackendInfo> backendInfo() async {
    final raw = await _invoke<Map<Object?, Object?>>('backendInfo');
    final map = raw ?? const <Object?, Object?>{};
    return SecureStoreBackendInfo(
      backendId: map['backendId'] is String
          ? map['backendId']! as String
          : 'method_channel',
      displayName: map['displayName'] is String
          ? map['displayName']! as String
          : '系统安全存储',
      platform:
          map['platform'] is String ? map['platform']! as String : 'unknown',
      isAvailable:
          map['isAvailable'] is bool ? map['isAvailable']! as bool : true,
      details: map['details'] is String ? map['details']! as String : '',
    );
  }

  @override
  Future<bool> verify(bool Function(String secret) validator) async {
    final secret = await _readSecret();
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
    final secret = await _readSecret();
    if (secret == null || secret.isEmpty) {
      return text;
    }
    return const SecretRedactor().redact(text, [secret]);
  }

  @override
  Future<bool> containsSecret(String text) async {
    final secret = await _readSecret();
    if (secret == null || secret.isEmpty) {
      return false;
    }
    return const SecretRedactor().containsSecret(text, [secret]);
  }

  Future<String?> _readSecret() async {
    final value = await _invoke<String>('read', {'keyId': keyId});
    if (value == null || value.isEmpty) {
      return null;
    }
    return value;
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw SecureStoreUnavailableException(operation: method);
    } on PlatformException {
      throw SecureStoreOperationException(operation: method);
    } on FormatException {
      throw SecureStoreOperationException(operation: method);
    }
  }

  @override
  String toString() {
    return 'MethodChannelSecureStore(channel: $channelName, '
        'keyId: $keyId, secret: [REDACTED])';
  }
}
