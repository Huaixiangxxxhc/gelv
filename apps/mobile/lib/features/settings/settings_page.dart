import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

import '../../core/adapter_exceptions.dart';
import '../../core/app_config.dart';
import '../../core/feature_matrix.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import '../packages/local_works_store.dart';
import '../packages/package_manager.dart';
import '../packages/works_export_service.dart';
import '../../services/file_picker_service.dart';
import '../assistant/rag/llm_client.dart';
import 'ai_provider_config_store.dart';
import 'api_key_store.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.keyStore,
    required this.packageManager,
    required this.worksStore,
    required this.exportService,
    required this.filePickerService,
    this.aiProviderConfigStore,
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final ApiKeyStore keyStore;
  final PackageManager packageManager;
  final LocalWorksStore worksStore;
  final WorksExportService exportService;
  final FilePickerService filePickerService;
  final AiProviderConfigStore? aiProviderConfigStore;
  final FeatureMatrix featureMatrix;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _baseUrlController = TextEditingController();
  final TextEditingController _modelController = TextEditingController();
  final TextEditingController _keyController = TextEditingController();

  bool _loadingState = true;
  bool _hasKey = false;
  bool _editing = false;
  bool _saving = false;
  bool _secureStoreUnavailable = false;
  bool _fetchingModels = false;
  List<String> _availableModels = const [];
  String? _modelsMessage;
  String? _fingerprint;
  SecureStoreBackendInfo? _backendInfo;
  String? _errorMessage;
  String? _statusMessage;
  late final AiProviderConfigStore _providerConfigStore;

  @override
  void initState() {
    super.initState();
    _providerConfigStore =
        widget.aiProviderConfigStore ?? AiProviderConfigStore();
    _refreshKeyState();
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _modelController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _refreshKeyState() async {
    if (mounted) {
      setState(() {
        _loadingState = true;
        _secureStoreUnavailable = false;
        _errorMessage = null;
      });
    }
    try {
      final backendInfo = await widget.keyStore.backendInfo();
      final hasKey = await widget.keyStore.hasKey();
      final fingerprint = hasKey ? await widget.keyStore.fingerprint() : null;
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingState = false;
        _hasKey = hasKey;
        _editing = !hasKey;
        _backendInfo = backendInfo;
        _fingerprint = fingerprint;
      });
      unawaited(_loadSavedProviderConfig());
    } on SecureStoreUnavailableException {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingState = false;
        _secureStoreUnavailable = true;
        _hasKey = false;
        _fingerprint = null;
        _errorMessage = '系统安全存储不可用，已失败关闭：不会写入偏好设置、数据库、文件或内存替代存储。';
      });
    } on SecureStoreException {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingState = false;
        _errorMessage = '无法读取 Key 配置状态，请重试。';
      });
    }
  }

  Future<void> _loadSavedProviderConfig() async {
    try {
      final config = await _providerConfigStore.load();
      if (!mounted) {
        return;
      }
      var changed = false;
      if (_baseUrlController.text.isEmpty && config.baseUrl.isNotEmpty) {
        _baseUrlController.text = config.baseUrl;
        changed = true;
      }
      if (_modelController.text.isEmpty && config.model.isNotEmpty) {
        _modelController.text = config.model;
        changed = true;
      }
      if (changed && mounted) {
        setState(() {});
      }
      if (config.baseUrl.isNotEmpty &&
          _hasKey &&
          _availableModels.isEmpty &&
          !_fetchingModels) {
        unawaited(_fetchModels(silent: true));
      }
    } catch (_) {
      // 非敏感服务配置读取失败不影响 Key 管理与本地能力。
    }
  }

  Future<ApiKeyValidationResult> _verifyStoredKey() async {
    return widget.keyStore.verifySavedKey();
  }

  Future<void> _saveAndVerify() async {
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }
    final validation = widget.keyStore.validate(_keyController.text);
    if (!validation.isValid) {
      setState(() {
        _errorMessage = validation.message;
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
      _secureStoreUnavailable = false;
    });

    try {
      unawaited(
        _providerConfigStore.save(
          AiProviderConfig(
            baseUrl: _baseUrlController.text.trim(),
            model: _modelController.text.trim(),
          ),
        ),
      );
      await widget.keyStore.saveKey(_keyController.text);
      _keyController.clear();
      final result = await _verifyStoredKey();
      final fingerprint = await widget.keyStore.fingerprint();
      final backendInfo = await widget.keyStore.backendInfo();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _hasKey = true;
        _editing = false;
        _fingerprint = fingerprint;
        _backendInfo = backendInfo;
        if (result.isValid) {
          _statusMessage =
              '密钥已验证并保存到 ${backendInfo.displayName}（•••••••• · ${fingerprint ?? '指纹不可用'}）。';
        } else {
          _errorMessage = '密钥验证失败，请检查服务商配置后重试。';
        }
      });
      if (_baseUrlController.text.trim().isNotEmpty) {
        unawaited(_fetchModels(silent: true));
      }
    } on SecureStoreUnavailableException {
      _keyController.clear();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _secureStoreUnavailable = true;
        _hasKey = false;
        _fingerprint = null;
        _errorMessage = '系统安全存储不可用，已失败关闭且未写入任何明文替代位置。';
      });
    } catch (_) {
      _keyController.clear();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errorMessage = '密钥保存失败，未写入任何明文回退位置。';
      });
    }
  }

  Future<void> _saveProviderConfig() async {
    final baseError = _validateBaseUrl(_baseUrlController.text);
    if (baseError != null) {
      setState(() {
        _errorMessage = baseError;
        _statusMessage = null;
      });
      return;
    }
    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await _providerConfigStore.save(
        AiProviderConfig(
          baseUrl: _baseUrlController.text.trim(),
          model: _modelController.text.trim(),
        ),
      );
      final saved = await _providerConfigStore.load();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _statusMessage =
            '服务配置已保存：Base URL ${saved.effectiveBaseUrl} · 模型 ${saved.effectiveModel}。';
      });
      if (saved.baseUrl.isNotEmpty) {
        unawaited(_fetchModels(silent: true));
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errorMessage = '服务配置保存失败，请重试。';
      });
    }
  }

  Future<void> _verifyExisting() async {
    if (!_hasKey) {
      return;
    }
    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final result = await _verifyStoredKey();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        if (result.isValid) {
          _statusMessage = '已保存密钥验证通过（•••••••• · ${_fingerprint ?? '指纹不可用'}）。';
        } else {
          _errorMessage = '已保存密钥验证失败，请更换密钥或检查配置。';
        }
      });
    } on SecureStoreUnavailableException {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _secureStoreUnavailable = true;
        _errorMessage = '系统安全存储不可用，已失败关闭且未回退到明文存储。';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errorMessage = '无法使用已保存密钥，请重新配置。';
      });
    }
  }

  void _beginEdit() {
    setState(() {
      _editing = true;
      _errorMessage = null;
      _statusMessage = null;
      _keyController.clear();
    });
    if (_baseUrlController.text.trim().isNotEmpty && _hasKey) {
      unawaited(_fetchModels(silent: true));
    }
  }

  void _cancelEdit() {
    if (!_hasKey) {
      return;
    }
    setState(() {
      _editing = false;
      _keyController.clear();
      _errorMessage = null;
    });
  }

  Future<void> _deleteKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('删除 API Key？'),
          content: const Text('删除后本机 AI 助手将不可用，核心校验、谱韵与资料查询不受影响。'),
          actions: [
            TextButton(
              key: const Key('settings-delete-cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('settings-delete-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await widget.keyStore.deleteKey();
      _keyController.clear();
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _hasKey = false;
        _editing = true;
        _fingerprint = null;
        _statusMessage = '密钥已从本机存储删除，当前状态为未配置。';
      });
    } on SecureStoreUnavailableException {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _secureStoreUnavailable = true;
        _errorMessage = '系统安全存储不可用，无法删除密钥。';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _errorMessage = '删除密钥失败，请稍后重试。';
      });
    }
  }

  String? _validateBaseUrl(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(text);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '请输入有效的 API Base URL';
    }
    if (uri.userInfo.isNotEmpty) {
      return 'URL 不得内嵌用户名、密码或令牌';
    }
    final forbiddenQueryKeys = ['key', 'token', 'secret', 'authorization'];
    for (final key in uri.queryParameters.keys) {
      final lower = key.toLowerCase();
      if (forbiddenQueryKeys.any((word) => lower.contains(word))) {
        return 'URL 查询参数不得携带凭据';
      }
    }
    if (uri.scheme == 'https') {
      return null;
    }
    final isLoopback =
        uri.scheme == 'http' &&
        (uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.host == '::1');
    if (isLoopback) {
      return null;
    }
    return '远程地址必须使用 HTTPS；HTTP 仅允许本机回环地址';
  }

  String get _effectiveBasePreview {
    final typed = _baseUrlController.text.trim();
    if (typed.isNotEmpty) {
      return typed;
    }
    final envValue = AppConfig.aiBaseUrlOverride.trim();
    return envValue.isNotEmpty ? envValue : '未配置（请选择或填写服务商）';
  }

  String get _effectiveModelPreview {
    final typed = _modelController.text.trim();
    return typed.isNotEmpty ? typed : AppConfig.aiModel;
  }

  void _applyProviderPreset(String baseUrl, String model) {
    setState(() {
      _baseUrlController.text = baseUrl;
      _modelController.text = model;
      _errorMessage = null;
      _availableModels = const [];
      _modelsMessage = null;
    });
    if (_hasKey || _keyController.text.trim().isNotEmpty) {
      unawaited(_fetchModels(silent: true));
    }
  }

  void _clearProviderPreset() {
    setState(() {
      _baseUrlController.clear();
      _modelController.clear();
      _errorMessage = null;
      _availableModels = const [];
      _modelsMessage = null;
    });
  }

  Future<void> _fetchModels({bool silent = false}) async {
    final baseUrl = _baseUrlController.text.trim();
    if (baseUrl.isEmpty) {
      if (!silent) {
        setState(() {
          _errorMessage = '请先填写 API Base URL，再拉取供应商支持模型。';
          _modelsMessage = null;
        });
      }
      return;
    }
    String? apiKey;
    final typedKey = _keyController.text.trim();
    if (typedKey.isNotEmpty) {
      final validation = widget.keyStore.validate(typedKey);
      if (!validation.isValid) {
        if (!silent) {
          setState(() => _errorMessage = validation.message);
        }
        return;
      }
      apiKey = typedKey;
    } else if (_hasKey) {
      try {
        apiKey = await widget.keyStore.withSecretForRequest(
          (secret) async => secret,
        );
      } on StateError catch (error) {
        if (!silent) {
          setState(() => _errorMessage = error.message);
        }
        return;
      }
    }
    if (apiKey == null) {
      if (!silent) {
        setState(() {
          _errorMessage = '请先填写或保存 API Key，再拉取供应商支持模型。';
          _modelsMessage = null;
        });
      }
      return;
    }
    setState(() {
      _fetchingModels = true;
      _modelsMessage = null;
      if (!silent) {
        _errorMessage = null;
      }
    });
    try {
      final models = await fetchOpenAiModels(baseUrl: baseUrl, apiKey: apiKey);
      if (!mounted) {
        return;
      }
      final current = _modelController.text.trim();
      setState(() {
        _fetchingModels = false;
        _availableModels = models;
        if (current.isEmpty && models.isNotEmpty) {
          _modelController.text = models.first;
        }
        _modelsMessage = current.isNotEmpty && !models.contains(current)
            ? '已拉取 ${models.length} 个模型；当前模型“$current”不在供应商返回列表中，请重新选择。'
            : '已拉取 ${models.length} 个供应商支持模型。';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      final message = error is AdapterException
          ? error.message
          : '模型列表拉取失败：$error';
      setState(() {
        _fetchingModels = false;
        _modelsMessage = message;
        if (!silent) {
          _errorMessage = message;
        }
      });
    }
  }

  Widget _buildProviderPresets() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ActionChip(
          key: const Key('settings-preset-openai'),
          label: const Text('OpenAI 预设'),
          onPressed: () =>
              _applyProviderPreset('https://api.openai.com/v1', 'gpt-4o-mini'),
        ),
        ActionChip(
          key: const Key('settings-preset-deepseek'),
          label: const Text('DeepSeek 预设'),
          onPressed: () => _applyProviderPreset(
            'https://api.deepseek.com/v1',
            'deepseek-chat',
          ),
        ),
        ActionChip(
          key: const Key('settings-preset-custom'),
          label: const Text('清空为自定义'),
          onPressed: _clearProviderPreset,
        ),
      ],
    );
  }

  Widget _buildModelTools() {
    final current = _modelController.text.trim();
    final inList = _availableModels.contains(current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('settings-fetch-models-button'),
            onPressed: (_fetchingModels || _saving)
                ? null
                : () => _fetchModels(),
            icon: _fetchingModels
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_outlined),
            label: Text(_fetchingModels ? '正在拉取模型...' : '拉取供应商支持模型'),
          ),
        ),
        if (_modelsMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _modelsMessage!,
            key: const Key('settings-models-message'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppPalette.mutedInk),
          ),
        ],
        if (_availableModels.isNotEmpty) ...[
          const SizedBox(height: 8),
          InputDecorator(
            decoration: InputDecoration(
              labelText: '供应商支持模型（${_availableModels.length}）',
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('settings-model-dropdown'),
                value: inList ? current : null,
                isExpanded: true,
                hint: Text(
                  current.isEmpty ? '选择模型' : '当前不在列表：$current',
                  overflow: TextOverflow.ellipsis,
                ),
                items: [
                  for (final model in _availableModels)
                    DropdownMenuItem(
                      value: model,
                      child: Text(model, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _modelController.text = value);
                  }
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                title: '设置',
                subtitle: '配置用户自备模型服务；密钥只进入安全存储抽象，导出与同步不包含明文 Key。',
              ),
              const SizedBox(height: 18),
              if (_loadingState)
                const AppStatePanel(
                  icon: Icons.settings_outlined,
                  title: '正在读取设置',
                  message: '正在检查本机是否已有可用 Key 配置。',
                  showProgress: true,
                )
              else if (_secureStoreUnavailable)
                AppStatePanel(
                  icon: Icons.gpp_bad_outlined,
                  title: '系统安全存储不可用',
                  message: _errorMessage ?? '已失败关闭：不会写入偏好设置、数据库、文件或内存替代存储。',
                  actionLabel: '重试检测',
                  onAction: _refreshKeyState,
                )
              else ...[
                if (_errorMessage != null) ...[
                  InlineNotice(
                    icon: Icons.error_outline,
                    message: _errorMessage!,
                    foreground: AppPalette.error,
                    background: AppPalette.errorSoft,
                  ),
                  const SizedBox(height: 12),
                ],
                if (_statusMessage != null) ...[
                  InlineNotice(
                    icon: Icons.check_circle_outline,
                    message: _statusMessage!,
                    foreground: AppPalette.success,
                    background: AppPalette.successSoft,
                  ),
                  const SizedBox(height: 12),
                ],
                if (!_hasKey) ...[
                  const InlineNotice(
                    icon: Icons.lock_outline,
                    message: '尚未配置 API Key。AI 助手保持降级，其他本地能力不受影响。',
                  ),
                  const SizedBox(height: 12),
                ],
                _buildSettingsPanel(context),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsPanel(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(
            title: '服务商与 BYOK API Key',
            subtitle: _hasKey && !_editing
                ? '当前已配置：•••••••• · ${_fingerprint ?? '指纹不可用'}'
                : '填写非敏感配置与 API Key；保存后仅显示掩码与截断指纹。',
          ),
          const SizedBox(height: 14),
          const _FieldLabel(text: '服务商'),
          const SizedBox(height: 6),
          Text(
            'OpenAI 兼容接口（支持自定义 Base URL 与模型）',
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '安全存储后端：${_backendInfo?.displayName ?? '检测中'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '当前生效接口：$_effectiveBasePreview · 模型 $_effectiveModelPreview',
            key: const Key('settings-effective-endpoint'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          if (_hasKey && !_editing) ...[
            _buildSavedActions(context),
            const SizedBox(height: 14),
            _buildProviderConfigForm(context),
          ] else
            _buildKeyForm(context),
          if (_saving) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(semanticsLabel: '正在保存或验证密钥'),
            const SizedBox(height: 8),
            Text(
              '正在保存或验证，密钥不会显示在进度提示中。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.mutedInk,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKeyForm(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildProviderPresets(),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('settings-base-url-field'),
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) {
              if (_availableModels.isNotEmpty || _modelsMessage != null) {
                setState(() {
                  _availableModels = const [];
                  _modelsMessage = null;
                });
              }
            },
            decoration: const InputDecoration(
              labelText: 'API Base URL（可选）',
              hintText: '填写 HTTPS 地址或本机回环地址',
            ),
            validator: _validateBaseUrl,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('settings-model-field'),
            controller: _modelController,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: '模型名称（可选）',
              hintText: '填写服务商提供的模型名称',
            ),
          ),
          const SizedBox(height: 12),
          _buildModelTools(),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('settings-key-field'),
            controller: _keyController,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'API Key',
              helperText: '保存后仅显示掩码，不回显完整值',
            ),
            validator: (value) {
              final result = widget.keyStore.validate(value ?? '');
              return result.isValid ? null : result.message;
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                key: const Key('settings-save-button'),
                onPressed: _saving ? null : _saveAndVerify,
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('保存并验证'),
              ),
              if (_hasKey)
                OutlinedButton(
                  onPressed: _saving ? null : _cancelEdit,
                  child: const Text('取消更换'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSavedActions(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        FilledButton.icon(
          key: const Key('settings-verify-button'),
          onPressed: _saving ? null : _verifyExisting,
          icon: const Icon(Icons.verified_outlined),
          label: const Text('验证'),
        ),
        OutlinedButton.icon(
          key: const Key('settings-modify-button'),
          onPressed: _saving ? null : _beginEdit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('更换 API Key'),
        ),
        OutlinedButton.icon(
          key: const Key('settings-delete-button'),
          onPressed: _saving ? null : _deleteKey,
          icon: const Icon(Icons.delete_outline),
          label: const Text('删除'),
          style: OutlinedButton.styleFrom(foregroundColor: AppPalette.error),
        ),
      ],
    );
  }

  Widget _buildProviderConfigForm(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _FieldLabel(text: '模型服务配置'),
        const SizedBox(height: 6),
        Text(
          '已保存 Key 后可单独修改 API Base URL 与模型名，无需重新输入 Key。'
          '支持基元律动等任意 OpenAI 兼容服务，请填写服务商提供的 Base URL 与模型名。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppPalette.mutedInk,
          ),
        ),
        const SizedBox(height: 10),
        _buildProviderPresets(),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('settings-base-url-field'),
          controller: _baseUrlController,
          keyboardType: TextInputType.url,
          autocorrect: false,
          onChanged: (_) {
            if (_availableModels.isNotEmpty || _modelsMessage != null) {
              setState(() {
                _availableModels = const [];
                _modelsMessage = null;
              });
            }
          },
          decoration: const InputDecoration(
            labelText: 'API Base URL（可选）',
            hintText: '例如 https://api.deepseek.com/v1',
          ),
          validator: _validateBaseUrl,
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('settings-model-field'),
          controller: _modelController,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '模型名称（可选）',
            hintText: '例如 deepseek-chat',
          ),
        ),
        const SizedBox(height: 12),
        _buildModelTools(),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('settings-save-provider-button'),
            onPressed: _saving ? null : _saveProviderConfig,
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存服务配置'),
          ),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}
