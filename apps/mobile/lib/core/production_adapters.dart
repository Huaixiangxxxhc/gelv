import '../features/assistant/assistant_models.dart';
import '../features/reference/reference_models.dart';
import '../features/spectra/spectra_models.dart';
import 'adapters.dart';

class UnavailableAssistantAdapter implements AssistantAdapter {
  const UnavailableAssistantAdapter();

  @override
  bool get supportsDemoFixtures => false;

  @override
  Future<AssistantLoadResult> loadScenario(
    AssistantScenario scenario, {
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) {
    throw StateError('生产构建尚未接入 AI 工具适配器。');
  }

  @override
  Future<AssistantLoadResult> ask({
    required String question,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) {
    throw StateError('生产构建尚未接入 AI 工具适配器。');
  }
}

class UnavailableSpectraAdapter implements SpectraAdapter {
  const UnavailableSpectraAdapter();

  @override
  Future<SpectraDataBundle> loadAll() {
    throw StateError('生产构建尚未接入谱韵数据适配器。');
  }
}

class UnavailableReferenceAdapter implements ReferenceAdapter {
  const UnavailableReferenceAdapter();

  @override
  Future<ReferenceIndexData> loadAll() {
    throw StateError('生产构建尚未接入资料库数据适配器。');
  }
}
