import '../adapters.dart';
import '../validation_adapter.dart';

class RuntimeAdapterSet {
  const RuntimeAdapterSet({
    required this.validation,
    required this.assistant,
    required this.spectra,
    required this.reference,
    required this.demoMode,
    required this.runtimeMockLabel,
  });

  final ValidationAdapter validation;
  final AssistantAdapter assistant;
  final SpectraAdapter spectra;
  final ReferenceAdapter reference;
  final bool demoMode;
  final String runtimeMockLabel;
}
