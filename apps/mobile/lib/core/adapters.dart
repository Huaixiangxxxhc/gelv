import '../features/assistant/assistant_models.dart';
import '../features/reference/reference_models.dart';
import '../features/spectra/spectra_models.dart';

abstract interface class AssistantAdapter {
  /// 仅测试/演示适配器支持场景夹具与模拟开关；生产 RAG 适配器为 false。
  bool get supportsDemoFixtures;

  Future<AssistantLoadResult> loadScenario(
    AssistantScenario scenario, {
    bool simulateDelay = false,
    bool simulateFailure = false,
  });

  /// 基于 RAG（内置词谱/韵表 + 在线拉取的诗词库/词典/典故）回答用户问题。
  Future<AssistantLoadResult> ask({
    required String question,
    bool simulateDelay = false,
    bool simulateFailure = false,
  });
}

abstract interface class SpectraAdapter {
  Future<SpectraDataBundle> loadAll();
}

abstract interface class ReferenceAdapter {
  Future<ReferenceIndexData> loadAll();
}
