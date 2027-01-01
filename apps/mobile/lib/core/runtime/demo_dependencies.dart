import '../../mock/mock_assistant_adapter.dart';
import '../../mock/mock_validation_adapter.dart';
import '../../mock/reference_mock_adapter.dart';
import '../../mock/spectra_mock_adapter.dart';
import '../validation_adapter.dart';
import 'adapter_set.dart';

ValidationAdapter createDemoValidationAdapter() {
  return MockValidationAdapter();
}

RuntimeAdapterSet createDemoAdapters() {
  final validation = MockValidationAdapter();
  final assistant = MockAssistantAdapter();
  final spectra = SpectraMockAdapter();
  final reference = ReferenceMockAdapter();
  return RuntimeAdapterSet(
    validation: validation,
    assistant: assistant,
    spectra: spectra,
    reference: reference,
    demoMode: true,
    runtimeMockLabel: [
      validation.debugLabel(),
      assistant.debugLabel(),
      spectra.debugLabel(),
      reference.debugLabel(),
    ].join('|'),
  );
}
