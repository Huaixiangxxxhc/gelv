import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/app_config.dart';
import 'package:gelv_mobile/core/ffi/ffi_validation_adapter.dart';
import 'package:gelv_mobile/core/mock_runtime_guard.dart';
import 'package:gelv_mobile/core/runtime/app_dependencies.dart';
import 'package:gelv_mobile/core/runtime/validation_adapter_factory.dart';
import 'package:gelv_mobile/core/remote_reference_adapter.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  test('factory follows GELV_PRODUCTION without demo fallback', () {
    final adapter = createValidationAdapter();
    final dependencies = createAppDependencies();

    if (AppConfig.production) {
      expect(adapter, isA<FfiValidationAdapter>());
      expect(adapter.isMock, isFalse);
      expect(dependencies.validationAdapter, isA<FfiValidationAdapter>());
      expect(dependencies.demoMode, isFalse);
      expect(dependencies.runtimeMockLabel, isEmpty);
      expect(dependencies.spectraAdapter, isA<BundledSpectraAdapter>());
      expect(dependencies.referenceAdapter, isA<RemoteReferenceAdapter>());
    } else {
      expect(adapter.isMock, isTrue);
      expect(dependencies.demoMode, isTrue);
      expect(dependencies.runtimeMockLabel, contains('GELV_MOCK_SENTINEL'));
    }
    dependencies.validationAdapter.dispose();
    adapter.dispose();
  });

  test('production mode blocks mock and memory store unless tests opt in', () {
    final previousMock = MockRuntimeGuard.allowMocksForTests;
    final previousMemory = InMemorySecureStore.allowInMemoryForTests;
    try {
      if (AppConfig.production) {
        MockRuntimeGuard.allowMocksForTests = false;
        InMemorySecureStore.allowInMemoryForTests = false;
        expect(MockValidationAdapter.new, throwsA(isA<StateError>()));
        expect(InMemorySecureStore.new, throwsA(isA<StateError>()));
      } else {
        MockRuntimeGuard.allowMocksForTests = false;
        InMemorySecureStore.allowInMemoryForTests = false;
        expect(MockValidationAdapter().isMock, isTrue);
        expect(InMemorySecureStore(), isA<InMemorySecureStore>());
      }
    } finally {
      MockRuntimeGuard.allowMocksForTests = previousMock;
      InMemorySecureStore.allowInMemoryForTests = previousMemory;
    }
  });
}
