import 'package:material_ui/material_ui.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

import '../../core/adapter_exceptions.dart';
import '../../core/adapters.dart';
import '../../core/feature_matrix.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import '../settings/api_key_store.dart';
import '../spectra/tone_pattern_text.dart';
import 'assistant_models.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage({
    super.key,
    required this.keyStore,
    required this.adapter,
    required this.onOpenSettings,
    this.featureMatrix = FeatureMatrix.fallback,
    this.demoMode,
  });

  final ApiKeyStore keyStore;
  final AssistantAdapter adapter;
  final VoidCallback onOpenSettings;
  final FeatureMatrix featureMatrix;

  /// 保留旧构造参数以兼容调用方；页面本身不再展示模拟控件。
  final bool? demoMode;

  @override
  State<AssistantPage> createState() => AssistantPageState();
}

class AssistantPageState extends State<AssistantPage> {
  bool _checkingKey = true;
  bool _hasKey = false;
  bool _storeUnavailable = false;
  bool _loading = false;
  String? _error;
  String? _groundingBlockedMessage;
  AssistantLoadResult? _result;
  final TextEditingController _questionController = TextEditingController();

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await refreshKeyState();
  }

  /// 设置页保存或删除 Key 后，返回 AI 助手页时刷新 Key 状态，避免停留在旧的降级态。
  Future<void> refreshKeyState() async {
    try {
      final hasKey = await widget.keyStore.hasKey();
      if (!mounted) {
        return;
      }
      final wasHasKey = _hasKey;
      setState(() {
        _checkingKey = false;
        _hasKey = hasKey;
        _storeUnavailable = false;
        if (!hasKey) {
          _result = null;
          _error = null;
          _groundingBlockedMessage = null;
        } else if (!wasHasKey) {
          _error = null;
          _groundingBlockedMessage = null;
        }
      });
    } on SecureStoreUnavailableException {
      if (!mounted) {
        return;
      }
      setState(() {
        _checkingKey = false;
        _hasKey = false;
        _storeUnavailable = true;
      });
    } on SecureStoreException {
      if (!mounted) {
        return;
      }
      setState(() {
        _checkingKey = false;
        _hasKey = false;
        _error = '无法读取安全存储状态，AI 助手保持降级。';
      });
    }
  }

  Future<void> _ask() async {
    final question = _questionController.text.trim();
    if (!_hasKey || question.isEmpty || _loading) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _groundingBlockedMessage = null;
      _result = null;
    });
    try {
      final result = await widget.adapter.ask(question: question);
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _result = result;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        if (error is AdapterException && error.isGroundingViolation) {
          _groundingBlockedMessage = error.message;
        } else {
          _error = error is AdapterException ? error.message : 'AI 请求失败，请稍后重试。';
        }
      });
    }
  }

  void _clearResponse() {
    setState(() {
      _result = null;
      _error = null;
      _groundingBlockedMessage = null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading(title: 'AI 助手'),
              const SizedBox(height: 18),
              _buildKeyAndScenarioControls(context),
              if (_hasKey && !_checkingKey) ...[
                const SizedBox(height: 14),
                _buildRagAskPanel(context),
              ],
              const SizedBox(height: 20),
              if (_checkingKey)
                const AppStatePanel(
                  icon: Icons.key_outlined,
                  title: '正在检查 Key 状态',
                  message: '只会读取“是否已配置”，不会在界面显示完整密钥。',
                )
              else if (!_hasKey)
                AppStatePanel(
                  icon: Icons.lock_outline,
                  title: _storeUnavailable ? '系统安全存储不可用' : 'AI 助手已降级',
                  message: _storeUnavailable
                      ? '已失败关闭，不会读取或保存任何明文密钥。校验、谱韵与资料仍可在本机使用。'
                      : '未配置用户自备 API Key，因此不展示模型回答。校验、谱韵、资料与设置仍可在本机使用。',
                  actionLabel: _storeUnavailable ? '查看设置状态' : '前往设置配置',
                  onAction: widget.onOpenSettings,
                )
              else if (_loading)
                const AppStatePanel(
                  icon: Icons.hourglass_empty,
                  title: '正在生成 AI 回答',
                  message: '正在检索内置词谱/韵表与在线资料并请求模型生成带来源引用的回答。',
                )
              else if (_error != null)
                AppStatePanel(
                  icon: Icons.error_outline,
                  title: 'AI 回答加载失败',
                  message: _error!,
                  actionLabel: '管理模型服务',
                  onAction: widget.onOpenSettings,
                )
              else if (_groundingBlockedMessage != null)
                AppStatePanel(
                  icon: Icons.gpp_bad_outlined,
                  title: '回答已拦截',
                  message: '这次回答未能提供可核验的来源，请补充更具体的问题后再试。',
                  actionLabel: '清空',
                  onAction: _clearResponse,
                )
              else if (_result == null)
                const AppStatePanel(
                  icon: Icons.question_answer_outlined,
                  title: '输入问题开始问答',
                  message: '支持的功能：格律校验，诗词/典故/韵表/词谱检索',
                )
              else
                _buildResponse(context, _result!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKeyAndScenarioControls(BuildContext context) {
    return _buildProductionKeyCard(context);
  }

  Widget _buildProductionKeyCard(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppPalette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  _hasKey
                      ? Icons.verified_user_outlined
                      : Icons.key_off_outlined,
                  size: 20,
                  color: _hasKey ? AppPalette.success : AppPalette.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _hasKey ? '已配置 API Key' : '未配置 API Key',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const Key('assistant-manage-key-button'),
                onPressed: widget.onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
                label: Text(_hasKey ? '管理 API Key' : '配置 API Key'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRagAskPanel(BuildContext context) {
    return Material(
      color: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppPalette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('assistant-question-field'),
              controller: _questionController,
              enabled: !_loading,
              minLines: 1,
              maxLines: 3,
              onSubmitted: (_) => _ask(),
              decoration: const InputDecoration(
                labelText: '向 AI 提问',
                hintText: '例如：忆江南正体的句式与韵脚是什么？平水韵里“看”在哪个韵部？',
                prefixIcon: Icon(Icons.manage_search_outlined),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                Tooltip(
                  message: '检索资料并向 AI 提问',
                  child: FilledButton.icon(
                    key: const Key('assistant-ask-button'),
                    onPressed: _loading ? null : _ask,
                    icon: const Icon(Icons.send_outlined),
                    label: const Text('提问'),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('assistant-clear-button-rag'),
                  onPressed: _loading ? null : _clearResponse,
                  icon: const Icon(Icons.clear_all),
                  label: const Text('清空'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponse(BuildContext context, AssistantLoadResult result) {
    final response = result.response;
    final theme = Theme.of(context);
    final verification = _verificationData(response);
    return Column(
      key: const Key('assistant-response'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildThinkingPanel(context, response),
        const SizedBox(height: 12),
        Text(
          response.message,
          key: const Key('assistant-response-message'),
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
        ),
        if (verification != null) ...[
          const SizedBox(height: 12),
          _buildVerificationPanel(context, verification),
        ],
        if (response.evidence.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionHeading(title: '参考资料'),
          const SizedBox(height: 10),
          for (var index = 0; index < response.evidence.length; index++) ...[
            _EvidenceCard(index: index, evidence: response.evidence[index]),
            if (index != response.evidence.length - 1)
              const SizedBox(height: 12),
          ],
        ],
      ],
    );
  }

  Map<String, dynamic>? _verificationData(AssistantResponse response) {
    final rag = response.structuredData?['rag'];
    if (rag is! Map<String, dynamic>) {
      return null;
    }
    final verification = rag['verification'];
    if (verification is Map<String, dynamic>) {
      return verification;
    }
    return null;
  }

  Widget _buildVerificationPanel(
    BuildContext context,
    Map<String, dynamic> verification,
  ) {
    final theme = Theme.of(context);
    final title = verification['title'] is String
        ? verification['title'] as String
        : '格律对照';
    final confidence = verification['confidence'] is num
        ? (verification['confidence'] as num).toDouble()
        : 0.0;
    final rawLines = verification['lines'];
    final lines = <Map<String, dynamic>>[];
    if (rawLines is List) {
      for (final item in rawLines) {
        if (item is Map<String, dynamic>) {
          lines.add(item);
        } else if (item is Map) {
          lines.add(Map<String, dynamic>.from(item));
        }
      }
    }
    final topIssues = <String>[];
    if (verification['issues'] is List) {
      for (final item in verification['issues'] as List) {
        if (item is String && item.trim().isNotEmpty) {
          topIssues.add(item.trim());
        }
      }
    }
    final polyphoneNotes = <String>[];
    if (verification['polyphone_notes'] is List) {
      for (final item in verification['polyphone_notes'] as List) {
        if (item is String && item.trim().isNotEmpty) {
          polyphoneNotes.add(item.trim());
        }
      }
    }
    final rowStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.7,
      letterSpacing: 0,
    );
    return Semantics(
      container: true,
      label: '格律逐字对照，$title',
      child: Container(
        key: const Key('assistant-verification-panel'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '格律逐字对照 · $title',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (confidence > 0)
                  Text(
                    '匹配度 ${(confidence * 100).toStringAsFixed(0)}%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: AppPalette.info,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final entry in const [
                  ('平', '平（黑）'),
                  ('中', '中（绿）'),
                  ('仄', '仄（红）'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TonePatternText(
                        pattern: entry.$1,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(width: 4),
                      Text(entry.$2, style: theme.textTheme.bodySmall),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < lines.length; index++) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '第 ${index + 1} 句',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppPalette.mutedInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    TonePatternText(
                      key: Key('assistant-verification-pattern-${index + 1}'),
                      pattern: lines[index]['pattern'] is String
                          ? lines[index]['pattern'] as String
                          : '',
                      style: rowStyle,
                    ),
                    Text(
                      lines[index]['text'] is String
                          ? lines[index]['text'] as String
                          : '',
                      key: Key('assistant-verification-text-${index + 1}'),
                      style: rowStyle?.copyWith(color: AppPalette.ink),
                    ),
                    if (_verificationRhymeText(lines[index]) != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        _verificationRhymeText(lines[index])!,
                        key: Key('assistant-verification-rhyme-${index + 1}'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppPalette.mutedInk,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (lines[index]['issues'] is List &&
                        (lines[index]['issues'] as List).isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '本句提示：${(lines[index]['issues'] as List).join('；')}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppPalette.error,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (topIssues.isNotEmpty) ...[
              const Divider(height: 16),
              Text(
                '核对提示',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              for (final issue in topIssues.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '· $issue',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppPalette.warning,
                      height: 1.45,
                    ),
                  ),
                ),
            ],
            if (polyphoneNotes.isNotEmpty) ...[
              const Divider(height: 16),
              Text(
                '多音字提示',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              for (var index = 0; index < polyphoneNotes.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '· ${polyphoneNotes[index]}',
                    key: Key('assistant-verification-polyphone-$index'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppPalette.warning,
                      height: 1.45,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  String? _verificationRhymeText(Map<String, dynamic> line) {
    final rhyme = line['rhyme'];
    if (rhyme is! String || rhyme.trim().isEmpty) {
      return null;
    }
    final text = line['text'] is String ? line['text'] as String : '';
    final lastChar = text.isEmpty ? '' : String.fromCharCode(text.runes.last);
    return lastChar.isEmpty
        ? '韵脚韵部：${rhyme.trim()}'
        : '韵脚：$lastChar · ${rhyme.trim()}';
  }

  List<String> _thinkingSteps(AssistantResponse response) {
    final structured = response.structuredData;
    if (structured != null) {
      final rag = structured['rag'];
      if (rag is Map<String, dynamic> && rag['thinking_steps'] is List) {
        final steps = [
          for (final item in rag['thinking_steps'] as List)
            if (item is String && item.trim().isNotEmpty) item.trim(),
        ];
        if (steps.isNotEmpty) {
          return steps;
        }
      }
    }
    if (response.status == AssistantStatus.refused) {
      return const ['检索并筛选可核验资料。', '没有找到与问题对应的可核验内容，暂不能给出确定结论。'];
    }
    if (response.evidence.isNotEmpty) {
      final titles = response.evidence
          .take(3)
          .map((item) => item.title)
          .join('、');
      final suffix = response.evidence.length > 3 ? ' 等' : '';
      return [
        '检索并筛选 ${response.evidence.length} 条可核验来源：$titles$suffix。',
        '核对来源内容与问题的对应关系。',
        '完成 ${response.claims.length} 条事实主张与证据编号关联并通过引用校验。',
      ];
    }
    return const ['检索并筛选可核验资料。', '未检索到与问题对应的内容，暂不能给出有来源支持的结论。'];
  }

  Widget _buildThinkingPanel(BuildContext context, AssistantResponse response) {
    final theme = Theme.of(context);
    final steps = _thinkingSteps(response);
    return Material(
      color: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppPalette.border),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('assistant-thinking-panel'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(
            '思考过程',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            '推理摘要 · ${steps.length} 步',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          children: [
            for (var index = 0; index < steps.length; index++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: index == steps.length - 1 ? 0 : 8,
                ),
                child: Text(
                  '${index + 1}. ${steps[index]}',
                  key: Key('assistant-thinking-step-$index'),
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EvidenceCard extends StatelessWidget {
  const _EvidenceCard({required this.index, required this.evidence});

  final int index;
  final EvidenceItem evidence;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final author = evidence.author?.trim();
    final hasAuthor = author != null && author.isNotEmpty;
    return Semantics(
      key: Key('assistant-example-$index'),
      container: true,
      label: hasAuthor
          ? '来源引用：${evidence.title}，作者 $author，${evidence.quote}'
          : '来源引用：${evidence.title}，${evidence.quote}',
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: AppPalette.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          side: BorderSide(color: AppPalette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: KeyedSubtree(
            key: Key('assistant-source-$index-0'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '来源引用',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: AppPalette.info,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  evidence.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (hasAuthor) ...[
                  const SizedBox(height: 4),
                  Text(
                    '作者：$author',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppPalette.mutedInk,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      left: BorderSide(color: AppPalette.primary, width: 3),
                    ),
                  ),
                  child: Text(
                    evidence.quote,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
