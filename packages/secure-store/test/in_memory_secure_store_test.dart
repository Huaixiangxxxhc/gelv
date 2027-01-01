import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test('memory store is explicitly test-only and never exposes its secret',
      () async {
    const secret = 'memory-only-secret-value';
    final store = InMemorySecureStore();

    expect((await store.backendInfo()).backendId, 'in_memory_test');
    expect(await store.exists(), isFalse);
    expect(await store.fingerprint(), isNull);

    await store.write(secret);
    expect(await store.exists(), isTrue);
    expect(await store.verify((value) => value == secret), isTrue);
    expect(await store.fingerprint(), SecretFingerprint.sha256Prefix(secret));
    expect(store.toString(), isNot(contains(secret)));
    expect(store.toString(), contains('testOnly: true'));

    final redacted = await store.redact('token=$secret');
    expect(redacted, 'token=[REDACTED]');
    expect(await store.containsSecret(redacted), isFalse);

    await store.delete();
    expect(await store.exists(), isFalse);
    expect(await store.verify((_) => true), isFalse);
  });
}
