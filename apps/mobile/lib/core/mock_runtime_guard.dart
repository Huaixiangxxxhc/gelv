import 'app_config.dart';

class MockRuntimeGuard {
  const MockRuntimeGuard._();

  /// 仅由 `test/flutter_test_config.dart` 在测试进程中设置。
  static bool allowMocksForTests = false;

  static void assertAllowed(String adapterName) {
    if (AppConfig.production && !allowMocksForTests) {
      throw StateError('$adapterName 在生产模式禁用，不能构造 mock 适配器。');
    }
  }
}
