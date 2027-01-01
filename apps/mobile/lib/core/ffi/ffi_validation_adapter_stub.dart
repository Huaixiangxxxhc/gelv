import '../../models/validation_report.dart';
import '../engine_examples.dart';
import '../validation_adapter.dart';
import 'ffi_validation_exception.dart';

export 'ffi_validation_exception.dart';

class FfiValidationAdapter implements ValidationAdapter {
  FfiValidationAdapter({
    String? libraryPathOverride,
    String? datapackJsonOverride,
  });

  @override
  bool get isMock => false;

  Map<String, int> get debugCallCounts => const {};

  @override
  String debugLabel() => 'ffi_web_unavailable';

  @override
  Future<String> loadExampleText(EngineSnapshotExample example) async {
    return example.sampleText;
  }

  @override
  Future<ValidationReport> validate({
    required String text,
    required ValidationProfile profile,
    Genre genre = Genre.auto,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    throw const FfiValidationException(
      code: 'FFI_UNAVAILABLE_ON_WEB',
      message: 'Web 构建不加载本地 FFI 动态库，请使用移动端或桌面端生产包。',
    );
  }

  @override
  void dispose() {}
}
