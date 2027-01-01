import 'package:gelv_secure_store/gelv_secure_store.dart';

import '../../features/packages/local_works_store.dart';
import '../../features/packages/package_manager.dart';
import '../../features/packages/works_export_service.dart';
import '../../features/settings/api_key_store.dart';
import '../../features/settings/ai_provider_config_store.dart';
import '../../features/validation/report_export_service.dart';
import '../../services/file_picker_service.dart';
import '../../services/share_service.dart';
import '../adapters.dart';
import '../app_config.dart';
import '../validation_adapter.dart';
import 'adapter_set.dart';
import 'demo_dependencies.dart';
import 'production_dependencies.dart';

class AppDependencies {
  const AppDependencies({
    required this.validationAdapter,
    required this.assistantAdapter,
    required this.spectraAdapter,
    required this.referenceAdapter,
    required this.shareService,
    required this.filePickerService,
    required this.keyStore,
    required this.aiProviderConfigStore,
    required this.packageManager,
    required this.worksStore,
    required this.exportService,
    required this.reportExportService,
    required this.demoMode,
    required this.runtimeMockLabel,
  });

  final ValidationAdapter validationAdapter;
  final AssistantAdapter assistantAdapter;
  final SpectraAdapter spectraAdapter;
  final ReferenceAdapter referenceAdapter;
  final ShareService shareService;
  final FilePickerService filePickerService;
  final ApiKeyStore keyStore;
  final AiProviderConfigStore aiProviderConfigStore;
  final PackageManager packageManager;
  final LocalWorksStore worksStore;
  final WorksExportService exportService;
  final ReportExportService reportExportService;
  final bool demoMode;
  final String runtimeMockLabel;
}

AppDependencies createAppDependencies({
  ValidationAdapter? validationAdapter,
  AssistantAdapter? assistantAdapter,
  SpectraAdapter? spectraAdapter,
  ReferenceAdapter? referenceAdapter,
  ShareService? shareService,
  FilePickerService? filePickerService,
  ApiKeyStore? keyStore,
  AiProviderConfigStore? aiProviderConfigStore,
  PackageManager? packageManager,
  LocalWorksStore? worksStore,
  WorksExportService? exportService,
  ReportExportService? reportExportService,
}) {
  final resolvedKeyStore = keyStore ?? ApiKeyStore(createPlatformSecureStore());
  final resolvedProviderConfigStore =
      aiProviderConfigStore ?? AiProviderConfigStore();
  final RuntimeAdapterSet adapters = AppConfig.production
      ? createProductionAdapters(
          keyStore: resolvedKeyStore,
          providerConfigStore: resolvedProviderConfigStore,
        )
      : createDemoAdapters();
  final resolvedWorksStore = worksStore ?? LocalWorksStore();
  final resolvedShare = shareService ?? PluginShareService();
  final resolvedFilePicker =
      filePickerService ?? const FileSelectorPickerService();
  final resolvedWorksExport =
      exportService ??
      WorksExportService(
        keyStore: resolvedKeyStore,
        worksStore: resolvedWorksStore,
      );
  final resolvedReportExport =
      reportExportService ??
      ReportExportService(
        keyStore: resolvedKeyStore,
        shareService: resolvedShare,
      );
  return AppDependencies(
    validationAdapter: validationAdapter ?? adapters.validation,
    assistantAdapter: assistantAdapter ?? adapters.assistant,
    spectraAdapter: spectraAdapter ?? adapters.spectra,
    referenceAdapter: referenceAdapter ?? adapters.reference,
    shareService: resolvedShare,
    filePickerService: resolvedFilePicker,
    keyStore: resolvedKeyStore,
    aiProviderConfigStore: resolvedProviderConfigStore,
    packageManager: packageManager ?? PackageManager(),
    worksStore: resolvedWorksStore,
    exportService: resolvedWorksExport,
    reportExportService: resolvedReportExport,
    demoMode:
        adapters.demoMode &&
        validationAdapter == null &&
        assistantAdapter == null &&
        spectraAdapter == null &&
        referenceAdapter == null,
    runtimeMockLabel: adapters.runtimeMockLabel,
  );
}
