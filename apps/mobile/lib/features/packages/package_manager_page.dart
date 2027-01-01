import 'package:material_ui/material_ui.dart';

import '../../core/feature_matrix.dart';
import '../../services/file_picker_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/feature_badges.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_badge.dart';
import 'local_works_store.dart';
import 'package_manager.dart';
import 'package_models.dart';
import 'works_export_service.dart';

enum _PackageAction { install, update, rollback, delete }

class PackageManagerPage extends StatefulWidget {
  const PackageManagerPage({
    super.key,
    required this.manager,
    required this.worksStore,
    required this.exportService,
    this.filePickerService,
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final PackageManager manager;
  final LocalWorksStore worksStore;
  final WorksExportService exportService;
  final FilePickerService? filePickerService;
  final FeatureMatrix featureMatrix;

  @override
  State<PackageManagerPage> createState() => _PackageManagerPageState();
}

class _PackageManagerPageState extends State<PackageManagerPage> {
  final TextEditingController _draftTitleController = TextEditingController();
  final TextEditingController _draftTextController = TextEditingController();
  final TextEditingController _importController = TextEditingController();

  bool _loading = true;
  String? _loadError;
  String? _busyPackageId;
  String? _lastFailedPackageId;
  _PackageAction? _lastFailedAction;
  String? _operationMessage;
  String? _operationError;
  String? _exportPreview;
  String? _exportError;
  String? _importMessage;
  String? _importError;
  String? _fileStatus;
  String? _fileError;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _draftTitleController.dispose();
    _draftTextController.dispose();
    _importController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      await widget.manager.load();
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = error is PackageManagerException
            ? error.message
            : '数据包目录加载失败，请稍后重试。';
      });
    }
  }

  void _setOffline(bool value) {
    widget.manager.setOffline(value);
    setState(() {
      _operationError = null;
      _operationMessage = null;
    });
  }

  Future<void> _runPackageAction(
    String packageId,
    _PackageAction action,
  ) async {
    setState(() {
      _busyPackageId = packageId;
      _operationError = null;
      _operationMessage = null;
      _lastFailedPackageId = null;
      _lastFailedAction = null;
    });
    try {
      switch (action) {
        case _PackageAction.install:
          await widget.manager.install(packageId);
          break;
        case _PackageAction.update:
          await widget.manager.update(packageId);
          break;
        case _PackageAction.rollback:
          await widget.manager.rollback(packageId);
          break;
        case _PackageAction.delete:
          await widget.manager.delete(packageId);
          break;
      }
      if (!mounted) {
        return;
      }
      final view = widget.manager.viewOf(packageId);
      setState(() {
        _busyPackageId = null;
        _operationMessage = switch (action) {
          _PackageAction.install =>
            '已安装 ${view.info.name} ${view.currentVersion?.version ?? ''}',
          _PackageAction.update =>
            '已更新 ${view.info.name} 到 ${view.currentVersion?.version ?? ''}',
          _PackageAction.rollback =>
            '已回滚 ${view.info.name} 到 ${view.currentVersion?.version ?? ''}',
          _PackageAction.delete => '已删除扩展包 ${view.info.name}，作品草稿保持不变。',
        };
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busyPackageId = null;
        _operationError = error is PackageManagerException
            ? error.message
            : '数据包操作失败，请重试。';
        _lastFailedPackageId = packageId;
        _lastFailedAction = action;
      });
    }
  }

  void _retryLastOperation() {
    final packageId = _lastFailedPackageId;
    final action = _lastFailedAction;
    if (packageId != null && action != null) {
      _runPackageAction(packageId, action);
    }
  }

  void _saveDraft() {
    final title = _draftTitleController.text.trim();
    final text = _draftTextController.text.trim();
    if (title.isEmpty || text.isEmpty) {
      setState(() => _operationError = '草稿标题与正文不能为空。');
      return;
    }
    final draft = widget.worksStore.saveDraft(title: title, text: text);
    _draftTitleController.clear();
    _draftTextController.clear();
    setState(() {
      _operationError = null;
      _operationMessage = '草稿“${draft.title}”已保存；数据包更新、回滚、删除不会覆盖它。';
    });
  }

  Future<void> _exportWorks() async {
    setState(() {
      _exportError = null;
      _exportPreview = null;
    });
    try {
      final text = await widget.exportService.exportJson();
      if (!mounted) {
        return;
      }
      setState(() => _exportPreview = text);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _exportError = error is WorksImportException
            ? error.message
            : '导出失败，未生成不安全的文件。';
      });
    }
  }

  Future<void> _importWorks() async {
    setState(() {
      _importError = null;
      _importMessage = null;
    });
    try {
      final result = await widget.exportService.importJson(
        _importController.text,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _importMessage = result.summary;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _importError = error is WorksImportException
            ? error.message
            : '导入失败：数据格式不受支持。';
      });
    }
  }

  Future<void> _exportToFile() async {
    final picker = widget.filePickerService;
    if (picker == null) {
      return;
    }
    setState(() {
      _fileStatus = null;
      _fileError = null;
    });
    try {
      final text = await widget.exportService.exportJson();
      final saved = await picker.saveTextFile(
        suggestedName:
            'gelv-export-${DateTime.now().toUtc().millisecondsSinceEpoch}.json',
        contents: text,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (saved) {
          _exportPreview = text;
          _fileStatus = '已保存到所选文件，内容已脱敏且不含 API Key。';
        } else {
          _fileStatus = '已取消导出文件保存，未写入任何文件。';
        }
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _fileError = error is FilePickerException
            ? error.message
            : '导出文件保存失败，请检查权限后重试。';
      });
    }
  }

  Future<void> _pickImportFile() async {
    final picker = widget.filePickerService;
    if (picker == null) {
      return;
    }
    setState(() {
      _fileStatus = null;
      _fileError = null;
    });
    try {
      final file = await picker.pickJsonFile();
      if (!mounted) {
        return;
      }
      if (file == null) {
        setState(() => _fileStatus = '已取消文件选择。');
        return;
      }
      _importController.text = file.content;
      setState(() {
        _fileStatus = '已读取 ${file.name}，点击“导入并合并”继续校验与合并。';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _fileError = error is FilePickerException
            ? error.message
            : '无法读取所选文件，请检查权限后重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('离线数据包与导入导出')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeading(
                    title: '离线数据包与导入导出',
                    subtitle: '管理基础包、扩展包、回滚与本地草稿；下载更新与用户作品严格隔离。',
                    badge:
                        widget.featureMatrix
                            .feature('offline_packages')
                            .showsExperimentalBadge
                        ? const ExperimentalBadge(
                            key: Key('experimental-badge-offline_packages'),
                          )
                        : null,
                  ),
                  const SizedBox(height: 14),
                  _buildOfflineControl(context),
                  const SizedBox(height: 14),
                  if (_loading)
                    const AppStatePanel(
                      icon: Icons.inventory_2_outlined,
                      title: '正在载入数据包目录',
                      message: '正在读取基础包与扩展包版本信息。',
                    )
                  else if (_loadError != null)
                    AppStatePanel(
                      icon: Icons.error_outline,
                      title: '数据包目录加载失败',
                      message: _loadError!,
                      actionLabel: '重试',
                      onAction: _loadCatalog,
                    )
                  else ...[
                    ..._buildOperationNotices(context),
                    ..._buildPackages(context),
                    const SizedBox(height: 24),
                    _buildDrafts(context),
                    const SizedBox(height: 24),
                    _buildImportExport(context),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOfflineControl(BuildContext context) {
    return Material(
      color: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppPalette.border),
      ),
      child: SwitchListTile(
        key: const Key('offline-mode-switch'),
        title: const Text('离线模式'),
        subtitle: Text(
          widget.manager.isOffline
              ? '离线：下载/更新/回滚/删除已禁用，本地校验、谱韵、韵表、逆配、诗词库与词典仍可用。'
              : '在线：允许下载、更新、回滚与删除数据包。',
        ),
        value: widget.manager.isOffline,
        onChanged: _setOffline,
      ),
    );
  }

  List<Widget> _buildOperationNotices(BuildContext context) {
    final result = <Widget>[];
    if (_operationError != null) {
      result.add(
        InlineNotice(
          icon: Icons.error_outline,
          message: _operationError!,
          foreground: AppPalette.error,
          background: AppPalette.errorSoft,
          actionLabel: _lastFailedPackageId == null ? null : '重试',
          onAction: _lastFailedPackageId == null ? null : _retryLastOperation,
        ),
      );
      result.add(const SizedBox(height: 10));
    }
    if (_operationMessage != null) {
      result.add(
        InlineNotice(
          icon: Icons.check_circle_outline,
          message: _operationMessage!,
          foreground: AppPalette.success,
          background: AppPalette.successSoft,
        ),
      );
      result.add(const SizedBox(height: 10));
    }
    return result;
  }

  List<Widget> _buildPackages(BuildContext context) {
    final views = widget.manager.views;
    return [
      SectionHeading(
        title: '数据包目录',
        subtitle: '目录版本 ${widget.manager.catalog.catalogVersion} · 校验和显示为截断摘要',
      ),
      const SizedBox(height: 10),
      for (var index = 0; index < views.length; index++) ...[
        _buildPackageCard(context, views[index]),
        if (index != views.length - 1) const SizedBox(height: 12),
      ],
    ];
  }

  Widget _buildPackageCard(BuildContext context, PackageView view) {
    final theme = Theme.of(context);
    final package = view.info;
    final busy = _busyPackageId == package.id;
    final offline = widget.manager.isOffline;
    final visual = _stateVisual(view.state);
    final history = widget.manager.historyFor(package.id);
    return Container(
      key: Key('package-card-${package.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                package.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              StatusBadge(
                label: visual.label,
                icon: visual.icon,
                foreground: visual.foreground,
                background: visual.background,
              ),
              if (package.isBase) const _SmallTag(label: '基础包'),
              if (view.canRollback)
                _SmallTag(label: '可回滚 ${view.previousVersion!.version}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(package.description, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 5,
            children: [
              Text('包 ID：${package.id}'),
              Text('当前版本：${view.currentVersion?.version ?? '未安装'}'),
              Text('最新版本：${package.latestVersion.version}'),
              Text(
                '校验和：${(view.currentVersion ?? package.latestVersion).checksumShort}',
              ),
              Text(
                '大小：${(view.currentVersion ?? package.latestVersion).sizeBytes} B',
              ),
              Text('来源：${package.sourceId}'),
              Text('许可：${package.license}'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '组件：${package.components.join('、')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          if (busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(semanticsLabel: '正在处理数据包'),
            const SizedBox(height: 6),
            const Text('正在处理数据包，用户作品草稿不会被修改。'),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (view.state == PackageState.notInstalled)
                FilledButton.icon(
                  key: Key('package-install-${package.id}'),
                  onPressed: busy || offline
                      ? null
                      : () => _runPackageAction(
                          package.id,
                          _PackageAction.install,
                        ),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('安装'),
                ),
              if (view.state == PackageState.updateAvailable)
                FilledButton.icon(
                  key: Key('package-update-${package.id}'),
                  onPressed: busy || offline
                      ? null
                      : () => _runPackageAction(
                          package.id,
                          _PackageAction.update,
                        ),
                  icon: const Icon(Icons.system_update_outlined),
                  label: const Text('更新'),
                ),
              if (view.canRollback)
                OutlinedButton.icon(
                  key: Key('package-rollback-${package.id}'),
                  onPressed: busy || offline
                      ? null
                      : () => _runPackageAction(
                          package.id,
                          _PackageAction.rollback,
                        ),
                  icon: const Icon(Icons.undo_outlined),
                  label: const Text('回滚'),
                ),
              if (view.canDelete)
                OutlinedButton.icon(
                  key: Key('package-delete-${package.id}'),
                  onPressed: busy || offline
                      ? null
                      : () => _runPackageAction(
                          package.id,
                          _PackageAction.delete,
                        ),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('删除'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppPalette.error,
                  ),
                ),
              if (package.isBase) const Text('基础包不可删除'),
            ],
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            Text(
              '版本变化记录',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            for (final event in history.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${event.timestamp} · ${event.message}',
                  key: Key('package-history-${package.id}-${event.action}'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildDrafts(BuildContext context) {
    final theme = Theme.of(context);
    final works = widget.worksStore.works;
    final reports = widget.worksStore.reports;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '用户作品与草稿',
          subtitle: '数据包更新、回滚、删除只操作包目录，不覆盖用户作品、草稿或报告。',
        ),
        const SizedBox(height: 10),
        InlineNotice(
          icon: Icons.shield_outlined,
          message:
              '当前本地共有 ${works.length} 条草稿、${reports.length} 条报告摘要；数据包操作与此存储隔离。',
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('draft-title-field'),
          controller: _draftTitleController,
          decoration: const InputDecoration(labelText: '草稿标题'),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('draft-text-field'),
          controller: _draftTextController,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: '草稿正文 / 最近校验文本',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('save-draft-button'),
            onPressed: _saveDraft,
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存草稿'),
          ),
        ),
        const SizedBox(height: 12),
        for (final draft in works) ...[
          Container(
            key: Key('draft-${draft.id}'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppPalette.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  draft.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(draft.text),
                const SizedBox(height: 4),
                Text(
                  '${draft.id} · ${draft.updatedAt}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildImportExport(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '导入与导出',
          subtitle: '导出用户作品/报告 JSON，经安全存储脱敏；同 id 导入冲突时保留本地。',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              key: const Key('export-json-button'),
              onPressed: _exportWorks,
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('导出 JSON'),
            ),
            if (widget.filePickerService != null)
              OutlinedButton.icon(
                key: const Key('export-file-button'),
                onPressed: _exportToFile,
                icon: const Icon(Icons.save_alt_outlined),
                label: const Text('导出到文件'),
              ),
          ],
        ),
        if (_exportError != null) ...[
          const SizedBox(height: 10),
          InlineNotice(
            icon: Icons.error_outline,
            message: _exportError!,
            foreground: AppPalette.error,
            background: AppPalette.errorSoft,
          ),
        ],
        if (_exportPreview != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('export-preview-panel'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppPalette.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppPalette.border),
            ),
            child: SelectableText(
              _exportPreview!,
              key: const Key('export-json-preview'),
            ),
          ),
        ],
        if (_fileStatus != null) ...[
          const SizedBox(height: 10),
          InlineNotice(icon: Icons.info_outline, message: _fileStatus!),
        ],
        if (_fileError != null) ...[
          const SizedBox(height: 10),
          InlineNotice(
            icon: Icons.error_outline,
            message: _fileError!,
            foreground: AppPalette.error,
            background: AppPalette.errorSoft,
          ),
        ],
        const SizedBox(height: 14),
        TextField(
          key: const Key('import-json-field'),
          controller: _importController,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(
            labelText: '粘贴待导入 JSON',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              key: const Key('import-json-button'),
              onPressed: _importWorks,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('导入并合并'),
            ),
            if (widget.filePickerService != null)
              OutlinedButton.icon(
                key: const Key('pick-import-file-button'),
                onPressed: _pickImportFile,
                icon: const Icon(Icons.folder_open_outlined),
                label: const Text('从文件选择导入'),
              ),
          ],
        ),
        if (_importMessage != null) ...[
          const SizedBox(height: 10),
          InlineNotice(
            icon: Icons.check_circle_outline,
            message: _importMessage!,
            foreground: AppPalette.success,
            background: AppPalette.successSoft,
          ),
        ],
        if (_importError != null) ...[
          const SizedBox(height: 10),
          InlineNotice(
            icon: Icons.error_outline,
            message: _importError!,
            foreground: AppPalette.error,
            background: AppPalette.errorSoft,
          ),
        ],
      ],
    );
  }

  _PackageVisual _stateVisual(PackageState state) {
    switch (state) {
      case PackageState.notInstalled:
        return const _PackageVisual(
          label: '未安装',
          icon: Icons.inbox_outlined,
          foreground: AppPalette.mutedInk,
          background: AppPalette.paper,
        );
      case PackageState.installed:
        return const _PackageVisual(
          label: '已安装',
          icon: Icons.check_circle_outline,
          foreground: AppPalette.success,
          background: AppPalette.successSoft,
        );
      case PackageState.updateAvailable:
        return const _PackageVisual(
          label: '可更新',
          icon: Icons.system_update_alt_outlined,
          foreground: AppPalette.info,
          background: AppPalette.infoSoft,
        );
    }
  }
}

class _SmallTag extends StatelessWidget {
  const _SmallTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _PackageVisual {
  const _PackageVisual({
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;
}
