import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'method channel store supports write, verify, fingerprint, redact, delete',
      () async {
    const channel = MethodChannel('gelv/secure_store.test.success');
    const secret = 'channel-only-secret-value';
    String? stored;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments is Map
          ? Map<Object?, Object?>.from(call.arguments as Map)
          : const <Object?, Object?>{};
      switch (call.method) {
        case 'write':
          stored = args['value'] as String?;
          return null;
        case 'read':
          return stored;
        case 'exists':
          return stored != null;
        case 'delete':
          stored = null;
          return null;
        case 'backendInfo':
          return <String, Object?>{
            'backendId': 'windows_credential_manager',
            'displayName': 'Windows Credential Manager',
            'platform': 'windows',
            'isAvailable': true,
          };
      }
      throw MissingPluginException('unknown method');
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final store = MethodChannelSecureStore(
      channel: channel,
      keyId: 'test.key',
    );

    await store.write(secret);
    expect(await store.exists(), isTrue);
    expect(await store.verify((value) => value == secret), isTrue);
    expect(await store.fingerprint(), SecretFingerprint.sha256Prefix(secret));
    expect(await store.redact('Authorization: $secret'),
        'Authorization: [REDACTED]');
    expect(await store.containsSecret('Authorization: [REDACTED]'), isFalse);

    final backend = await store.backendInfo();
    expect(backend.backendId, 'windows_credential_manager');
    expect(backend.isAvailable, isTrue);
    expect(store.toString(), isNot(contains(secret)));

    await store.delete();
    expect(await store.exists(), isFalse);
  });

  test('method channel store fails closed when the channel is unavailable',
      () async {
    const channel = MethodChannel('gelv/secure_store.test.missing');
    const secret = 'must-not-leak-on-failure';
    final store = MethodChannelSecureStore(channel: channel);

    await expectLater(
      store.write(secret),
      throwsA(isA<SecureStoreUnavailableException>()),
    );
    try {
      await store.exists();
      fail('expected unavailable exception');
    } on SecureStoreUnavailableException catch (error) {
      expect(error.toString(), isNot(contains(secret)));
      expect(error.toString(), contains('失败关闭'));
    }
    await expectLater(
      store.verify((_) => true),
      throwsA(isA<SecureStoreUnavailableException>()),
    );
  });
}
