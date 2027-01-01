import '../adapter_exceptions.dart';

class FfiValidationException extends AdapterException {
  const FfiValidationException({
    required String code,
    required String message,
    this.retryable = false,
  }) : super(message, code: code);

  final bool retryable;
}
