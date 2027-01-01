import 'dart:async';

import 'package:gelv_mobile/core/mock_runtime_guard.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MockRuntimeGuard.allowMocksForTests = true;
  InMemorySecureStore.allowInMemoryForTests = true;
  await testMain();
}
