import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test('Windows Credential Manager FFI supports full lifecycle', () async {
    if (!Platform.isWindows) {
      return;
    }
    const secret = 'windows-ffi-secret-value';
    final keyId = 'gelv.test.${pid}.${DateTime.now().microsecondsSinceEpoch}';
    final store = WindowsCredentialSecureStore(keyId: keyId);
    try {
      await store.delete();
      expect(await store.exists(), isFalse);

      await store.write(secret);
      expect(await store.exists(), isTrue);
      expect(await store.verify((value) => value == secret), isTrue);
      expect(await store.fingerprint(), SecretFingerprint.sha256Prefix(secret));

      final redacted = await store.redact('Authorization: $secret');
      expect(redacted, 'Authorization: [REDACTED]');
      expect(await store.containsSecret(redacted), isFalse);
      expect(store.toString(), isNot(contains(secret)));

      await store.delete();
      expect(await store.exists(), isFalse);
    } finally {
      await store.delete();
    }
  });

  test('platform factory selects Windows FFI backend on Windows', () {
    if (!Platform.isWindows) {
      return;
    }
    final store = createPlatformSecureStore(keyId: 'gelv.test.factory');
    expect(store, isA<WindowsCredentialSecureStore>());
  });
}
