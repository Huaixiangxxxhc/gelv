import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test('wrapper validates, saves, verifies, redacts, and deletes', () async {
    const secret = 'memory-only-value';
    final store = ApiKeyStore(InMemorySecureStore());

    expect(store.validate('short').isValid, isFalse);
    expect(store.validate(secret).isValid, isTrue);
    expect(await store.hasKey(), isFalse);

    await store.saveKey(secret);
    expect(await store.hasKey(), isTrue);
    expect((await store.verifySavedKey()).isValid, isTrue);
    expect(await store.fingerprint(), startsWith('sha256:'));
    expect(await store.fingerprint(), isNot(contains(secret)));

    final exported = await store.redactForExport('{"api_key":"$secret"}');
    expect(exported, isNot(contains(secret)));
    expect(exported, contains('[REDACTED]'));
    expect(await store.containsSecretIn(exported), isFalse);

    await store.deleteKey();
    expect(await store.hasKey(), isFalse);
    expect((await store.verifySavedKey()).isValid, isFalse);
  });

  test('withSecretForRequest fails closed without key and runs callback when saved', () async {
    final store = ApiKeyStore(InMemorySecureStore());
    await expectLater(
      store.withSecretForRequest((_) async => 'unexpected'),
      throwsA(isA<StateError>()),
    );

    await store.saveKey('request-secret-123456');
    final result = await store.withSecretForRequest((secret) async {
      expect(secret, 'request-secret-123456');
      return secret.length;
    });
    expect(result, 21);
  });
}
