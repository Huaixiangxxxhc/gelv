import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test('redacts secrets with longer matches first and detects leftovers', () {
    const redactor = SecretRedactor();
    const text = 'prefix secret-123 and secret suffix';

    final redacted = redactor.redact(text, ['secret', 'secret-123']);

    expect(redacted, 'prefix [REDACTED] and [REDACTED] suffix');
    expect(
        redactor.containsSecret(redacted, ['secret', 'secret-123']), isFalse);
    expect(redactor.containsSecret(text, ['secret-123']), isTrue);
    expect(
      redactor.redact('nothing here', const ['', 'absent']),
      'nothing here',
    );
  });

  test('produces the standard SHA-256 fingerprint prefix', () {
    expect(
      SecretFingerprint.sha256Prefix('abc', hexChars: 64),
      'sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      SecretFingerprint.sha256Prefix('abc', hexChars: 12),
      'sha256:ba7816bf8f01',
    );
  });
}
