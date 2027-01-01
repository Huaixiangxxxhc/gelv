import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/adapters.dart';
import '../core/feature_matrix.dart';
import '../core/validation_adapter.dart';
import '../features/assistant/assistant_page.dart';
import '../features/packages/local_works_store.dart';
import '../features/packages/package_manager.dart';
import '../features/packages/works_export_service.dart';
import '../features/reference/reference_page.dart';
import '../features/settings/api_key_store.dart';
import '../features/settings/ai_provider_config_store.dart';
import '../features/settings/settings_page.dart';
import '../features/spectra/spectra_page.dart';
import '../features/validation/report_export_service.dart';
import '../features/validation/validation_page.dart';
import '../services/file_picker_service.dart';
import '../theme/app_theme.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.validationAdapter,
    required this.assistantAdapter,
    required this.spectraAdapter,
    required this.referenceAdapter,
    required this.packageManager,
    required this.worksStore,
    required this.exportService,
    required this.reportExportService,
    required this.filePickerService,
    required this.keyStore,
    this.aiProviderConfigStore,
    this.demoMode = false,
    this.runtimeMockLabel = '',
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final ValidationAdapter validationAdapter;
  final AssistantAdapter assistantAdapter;
  final SpectraAdapter spectraAdapter;
  final ReferenceAdapter referenceAdapter;
  final PackageManager packageManager;
  final LocalWorksStore worksStore;
  final WorksExportService exportService;
  final ReportExportService reportExportService;
  final FilePickerService filePickerService;
  final ApiKeyStore keyStore;
  final AiProviderConfigStore? aiProviderConfigStore;
  final bool demoMode;
  final String runtimeMockLabel;
  final FeatureMatrix featureMatrix;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const List<String> _titles = ['校验', '谱韵', '资料', 'AI 助手', '设置'];

  static const List<LogicalKeyboardKey> _digitKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
  ];

  int _selectedIndex = 0;
  late final List<Widget> _pages;
  final GlobalKey<AssistantPageState> _assistantPageKey =
      GlobalKey<AssistantPageState>();
  late final AiProviderConfigStore _providerConfigStore;

  @override
  void initState() {
    super.initState();
    _providerConfigStore =
        widget.aiProviderConfigStore ?? AiProviderConfigStore();
    _pages = [
      ValidationPage(
        adapter: widget.validationAdapter,
        exportService: widget.reportExportService,
        featureMatrix: widget.featureMatrix,
      ),
      SpectraPage(
        adapter: widget.spectraAdapter,
        featureMatrix: widget.featureMatrix,
      ),
      ReferencePage(
        adapter: widget.referenceAdapter,
        featureMatrix: widget.featureMatrix,
      ),
      AssistantPage(
        key: _assistantPageKey,
        keyStore: widget.keyStore,
        adapter: widget.assistantAdapter,
        onOpenSettings: () => _selectDestination(4),
        featureMatrix: widget.featureMatrix,
      ),
      SettingsPage(
        keyStore: widget.keyStore,
        aiProviderConfigStore: _providerConfigStore,
        packageManager: widget.packageManager,
        worksStore: widget.worksStore,
        exportService: widget.exportService,
        filePickerService: widget.filePickerService,
        featureMatrix: widget.featureMatrix,
      ),
    ];
  }

  void _selectDestination(int index) {
    if (index != _selectedIndex) {
      setState(() => _selectedIndex = index);
    }
    if (index == 3) {
      _assistantPageKey.currentState?.refreshKeyState();
    }
  }

  Map<ShortcutActivator, VoidCallback> _buildShortcuts() {
    final bindings = <ShortcutActivator, VoidCallback>{};
    for (var index = 0; index < _digitKeys.length; index++) {
      bindings[SingleActivator(_digitKeys[index], control: true)] = () =>
          _selectDestination(index);
      bindings[SingleActivator(_digitKeys[index], meta: true)] = () =>
          _selectDestination(index);
    }
    return bindings;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: _buildShortcuts(),
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 840) {
              return _buildWideLayout(context, constraints.maxWidth);
            }
            return _buildCompactLayout(context);
          },
        ),
      ),
    );
  }

  Widget _buildCompactLayout(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        actions: [
          if (widget.demoMode)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: _MockDataBadge(label: widget.runtimeMockLabel),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: IndexedStack(index: _selectedIndex, children: _pages),
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('primary-navigation-bar'),
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectDestination,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: '校验',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music),
            label: '谱韵',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: '资料',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'AI 助手',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context, double width) {
    final extended = width >= 1180;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        actions: [
          if (widget.demoMode)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: _MockDataBadge(label: widget.runtimeMockLabel),
              ),
            ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            key: const Key('primary-navigation-rail'),
            selectedIndex: _selectedIndex,
            onDestinationSelected: _selectDestination,
            extended: extended,
            minWidth: extended ? null : 76,
            labelType: extended ? null : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: extended
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_note_outlined),
                        SizedBox(width: 8),
                        Text('格律'),
                      ],
                    )
                  : const Icon(Icons.edit_note_outlined),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.fact_check_outlined),
                selectedIcon: Icon(Icons.fact_check),
                label: Text('校验'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music),
                label: Text('谱韵'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon: Icon(Icons.menu_book),
                label: Text('资料'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.auto_awesome_outlined),
                selectedIcon: Icon(Icons.auto_awesome),
                label: Text('AI 助手'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: Text('设置'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: SafeArea(
              top: false,
              child: IndexedStack(index: _selectedIndex, children: _pages),
            ),
          ),
        ],
      ),
    );
  }
}

class _MockDataBadge extends StatelessWidget {
  const _MockDataBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppPalette.warningSoft,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppPalette.warning),
        ),
        child: Text(
          'Mock 数据',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppPalette.warning,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
