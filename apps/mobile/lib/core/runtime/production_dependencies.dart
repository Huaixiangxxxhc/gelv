import '../ffi/ffi_validation_adapter_stub.dart'
    if (dart.library.io) '../ffi/ffi_validation_adapter.dart';
import '../production_adapters.dart';
import '../remote_reference_adapter.dart';
import '../validation_adapter.dart';
import '../../data/bundled_spectra_adapter.dart';
import '../../features/assistant/rag/rag_assistant_adapter.dart';
import '../../features/settings/ai_provider_config_store.dart';
import '../../features/settings/api_key_store.dart';
import 'adapter_set.dart';

ValidationAdapter createProductionValidationAdapter() {
  return FfiValidationAdapter();
}

RuntimeAdapterSet createProductionAdapters({
  ApiKeyStore? keyStore,
  AiProviderConfigStore? providerConfigStore,
}) {
  final spectra = BundledSpectraAdapter();
  final reference = RemoteReferenceAdapter();
  return RuntimeAdapterSet(
    validation: createProductionValidationAdapter(),
    assistant: keyStore != null
        ? RagAssistantAdapter(
            keyStore: keyStore,
            spectraLoader: spectra,
            referenceLoader: reference,
            providerConfigStore: providerConfigStore,
          )
        : const UnavailableAssistantAdapter(),
    // 词谱 + 韵表内置于安装包；诗词库/词典/典故等运行时从在线数据服务拉取。
    spectra: spectra,
    reference: reference,
    demoMode: false,
    runtimeMockLabel: '',
  );
}
