class SecretRedactor {
  const SecretRedactor();

  String redact(String text, Iterable<String> secrets) {
    var redacted = text;
    for (final secret in _orderedSecrets(secrets)) {
      redacted = redacted.replaceAll(secret, '[REDACTED]');
    }
    return redacted;
  }

  bool containsSecret(String text, Iterable<String> secrets) {
    for (final secret in _orderedSecrets(secrets)) {
      if (text.contains(secret)) {
        return true;
      }
    }
    return false;
  }

  List<String> _orderedSecrets(Iterable<String> secrets) {
    final unique = <String>{};
    for (final secret in secrets) {
      if (secret.isNotEmpty) {
        unique.add(secret);
      }
    }
    final ordered = unique.toList(growable: false);
    ordered.sort((left, right) {
      final byLength = right.length.compareTo(left.length);
      return byLength != 0 ? byLength : left.compareTo(right);
    });
    return ordered;
  }
}
