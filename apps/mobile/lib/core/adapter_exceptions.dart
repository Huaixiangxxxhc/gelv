class AdapterException implements Exception {
  const AdapterException(
    this.message, {
    this.code = 'ADAPTER_ERROR',
    this.isNotFound = false,
  });

  final String message;
  final String code;
  final bool isNotFound;

  bool get isGroundingViolation => code == 'GROUNDING_VIOLATION';

  @override
  String toString() => message;
}
