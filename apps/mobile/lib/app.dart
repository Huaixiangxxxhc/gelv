import 'package:material_ui/material_ui.dart';

import 'core/adapters.dart';
import 'core/feature_matrix.dart';
import 'core/runtime/app_dependencies.dart';
import 'core/validation_adapter.dart';
import 'features/packages/local_works_store.dart';
import 'features/packages/package_manager.dart';
import 'features/packages/works_export_service.dart';
import 'features/settings/api_key_store.dart';
import 'features/settings/ai_provider_config_store.dart';
import 'features/validation/report_export_service.dart';
import 'navigation/app_shell.dart';
import 'services/file_picker_service.dart';
import 'services/share_service.dart';
import 'theme/app_theme.dart';

class GelvApp extends StatefulWidget {
  const GelvApp({
    super.key,
    this.validationAdapter,
    this.assistantAdapter,
    this.spectraAdapter,
    this.referenceAdapter,
    this.packageManager,
    this.worksStore,
    this.exportService,
    this.shareService,
    this.filePickerService,
    this.reportExportService,
    this.keyStore,
    this.aiProviderConfigStore,
    this.featureMatrix,
  });

  final ValidationAdapter? validationAdapter;
  final AssistantAdapter? assistantAdapter;
  final SpectraAdapter? spectraAdapter;
  final ReferenceAdapter? referenceAdapter;
  final PackageManager? packageManager;
  final LocalWorksStore? worksStore;
  final WorksExportService? exportService;
  final ShareService? shareService;
  final FilePickerService? filePickerService;
  final ReportExportService? reportExportService;
  final ApiKeyStore? keyStore;
  final AiProviderConfigStore? aiProviderConfigStore;
  final FeatureMatrix? featureMatrix;

  @override
  State<GelvApp> createState() => _GelvAppState();
}

class _GelvAppState extends State<GelvApp> {
  late final AppDependencies _dependencies;
  late final FeatureMatrix _featureMatrix;

  @override
  void initState() {
    super.initState();
    _featureMatrix = widget.featureMatrix ?? FeatureMatrix.fallback;
    _dependencies = createAppDependencies(
      validationAdapter: widget.validationAdapter,
      assistantAdapter: widget.assistantAdapter,
      spectraAdapter: widget.spectraAdapter,
      referenceAdapter: widget.referenceAdapter,
      packageManager: widget.packageManager,
      worksStore: widget.worksStore,
      exportService: widget.exportService,
      shareService: widget.shareService,
      filePickerService: widget.filePickerService,
      reportExportService: widget.reportExportService,
      keyStore: widget.keyStore,
      aiProviderConfigStore: widget.aiProviderConfigStore,
    );
  }

  @override
  void dispose() {
    _dependencies.validationAdapter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '格律',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AppShell(
        validationAdapter: _dependencies.validationAdapter,
        assistantAdapter: _dependencies.assistantAdapter,
        spectraAdapter: _dependencies.spectraAdapter,
        referenceAdapter: _dependencies.referenceAdapter,
        packageManager: _dependencies.packageManager,
        worksStore: _dependencies.worksStore,
        exportService: _dependencies.exportService,
        reportExportService: _dependencies.reportExportService,
        filePickerService: _dependencies.filePickerService,
        keyStore: _dependencies.keyStore,
        aiProviderConfigStore: _dependencies.aiProviderConfigStore,
        demoMode: _dependencies.demoMode,
        runtimeMockLabel: _dependencies.runtimeMockLabel,
        featureMatrix: _featureMatrix,
      ),
    );
  }
}
