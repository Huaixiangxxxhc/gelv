import 'package:material_ui/material_ui.dart';

import '../../core/adapter_exceptions.dart';
import '../../core/feature_matrix.dart';
import '../../core/validation_adapter.dart';
import '../../models/validation_report.dart';
import '../../services/share_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_badge.dart';
import 'report_export_service.dart';

class ValidationPage extends StatefulWidget {
  const ValidationPage({
    super.key,
    required this.adapter,
    this.exportService,
    this.onReport,
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final ValidationAdapter adapter;
  final ReportExportService? exportService;
  final ValueChanged<ValidationReport>? onReport;
  final FeatureMatrix featureMatrix;

  @override
  State<ValidationPage> createState() => _ValidationPageState();
}

class _ValidationPageState extends State<ValidationPage> {
  final TextEditingController _textController = TextEditingController();
  final Map<String, GlobalKey> _charKeys = {};

  Genre _selectedGenre = Genre.shi;
  ValidationProfile _selectedProfile = ValidationProfile.strict;
  Severity? _issueFilter;
  bool _loading = false;
  bool _reportStale = false;
  String? _error;
  String? _noMatch;
  ValidationReport? _report;
  int? _selectedLine;
  int? _selectedCharIndex;
  String? _selectedIssueId;
  ReportExportFormat _exportFormat = ReportExportFormat.json;
  String? _exportPreview;
  String? _exportStatus;
  String? _exportError;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _clearEditor() {
    _textController.clear();
    setState(() {
      _report = null;
      _reportStale = false;
      _error = null;
      _noMatch = null;
      _issueFilter = null;
      _clearSelection();
    });
  }

  void _clearSelection() {
    _selectedLine = null;
    _selectedCharIndex = null;
    _selectedIssueId = null;
  }

  void _onTextChanged(String value) {
    setState(() {
      _error = null;
      _noMatch = null;
      if (value.trim().isEmpty) {
        _report = null;
        _reportStale = false;
        _clearSelection();
      } else if (_report != null) {
        _reportStale = true;
      }
    });
  }

  void _selectProfile(ValidationProfile profile) {
    if (profile == _selectedProfile) {
      return;
    }
    setState(() {
      _selectedProfile = profile;
      _report = null;
      _reportStale = false;
      _error = null;
      _noMatch = null;
      _issueFilter = null;
      _clearSelection();
    });
  }

  void _selectGenre(Genre genre) {
    if (genre == _selectedGenre) {
      return;
    }
    setState(() {
      _selectedGenre = genre;
      _report = null;
      _reportStale = false;
      _error = null;
      _noMatch = null;
      _issueFilter = null;
      _exportPreview = null;
      _exportStatus = null;
      _exportError = null;
      _clearSelection();
    });
  }

  Future<void> _runValidation() async {
    if (_textController.text.trim().isEmpty) {
      setState(() {
        _report = null;
        _reportStale = false;
        _error = null;
        _noMatch = null;
        _clearSelection();
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _noMatch = null;
      _report = null;
      _reportStale = false;
      _issueFilter = null;
      _exportPreview = null;
      _exportStatus = null;
      _exportError = null;
      _clearSelection();
    });

    try {
      final report = await widget.adapter.validate(
        text: _textController.text,
        profile: _selectedProfile,
        genre: _selectedGenre,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _report = report;
      });
      widget.onReport?.call(report);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        if (error is AdapterException) {
          if (error.isNotFound) {
            _noMatch = error.message;
          } else {
            _error = error.message;
          }
        } else if (error is FormatException) {
          _error = error.message;
        } else {
          _error = '校验失败，请稍后重试。';
        }
      });
    }
  }

  GlobalKey _charKeyFor(int line, int charIndex) {
    return _charKeys.putIfAbsent(
      '$line-$charIndex',
      () => GlobalKey(debugLabel: 'char-$line-$charIndex'),
    );
  }

  void _selectChar(
    int line,
    int charIndex, {
    String? issueId,
    bool shouldScroll = false,
  }) {
    setState(() {
      _selectedLine = line;
      _selectedCharIndex = charIndex;
      _selectedIssueId = issueId;
    });
    if (!shouldScroll) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final targetContext = _charKeys['$line-$charIndex']?.currentContext;
      if (targetContext == null) {
        return;
      }
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.25,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _exportReport(ValidationReport report) async {
    final service = widget.exportService;
    if (service == null) {
      return;
    }
    setState(() {
      _exportError = null;
      _exportStatus = null;
    });
    try {
      final text = await service.export(report, _exportFormat);
      if (!mounted) {
        return;
      }
      setState(() {
        _exportPreview = text;
        _exportStatus = '已生成 ${_exportFormat.label} 报告，并通过安全脱敏处理。';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _exportError = '报告导出失败，未生成不安全的文件。';
      });
    }
  }

  Future<void> _shareReport(ValidationReport report) async {
    final service = widget.exportService;
    if (service == null) {
      return;
    }
    setState(() {
      _exportError = null;
      _exportStatus = null;
    });
    try {
      final result = await service.share(report, _exportFormat);
      if (!mounted) {
        return;
      }
      setState(() {
        _exportPreview = result.text;
        _exportStatus = switch (result.outcome) {
          ShareOutcome.shared =>
            '已复用导出的 ${_exportFormat.label} 文本完成分享，未包含任何 API Key。',
          ShareOutcome.dismissed =>
            '已取消分享；导出的 ${_exportFormat.label} 文本仍保留，可直接保存。',
          ShareOutcome.fallbackClipboard =>
            '系统分享不可用或失败，已将脱敏后的 ${_exportFormat.label} 文本复制到剪贴板。',
        };
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _exportError = '分享失败，请重试导出或检查系统剪贴板权限。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _textController.text;
    final hasInput = text.trim().isNotEmpty;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                title: '校验',
                subtitle: '以规则引擎报告为核心，逐句、逐字核对平仄、韵脚、规则来源与多音字路径。',
              ),
              const SizedBox(height: 12),
              _buildGenreSelector(context),
              const SizedBox(height: 18),
              _buildControls(context),
              const SizedBox(height: 20),
              if (_loading)
                const AppStatePanel(
                  icon: Icons.hourglass_empty,
                  title: '正在校验',
                  message: '正在调用规则引擎并生成逐字校验报告。',
                  showProgress: true,
                )
              else if (_error != null)
                AppStatePanel(
                  icon: Icons.error_outline,
                  title: '校验未完成',
                  message: _error!,
                  actionLabel: '重试',
                  onAction: _runValidation,
                )
              else if (_noMatch != null)
                AppStatePanel(
                  icon: Icons.search_off_outlined,
                  title: '未匹配到校验结果',
                  message: _noMatch!,
                )
              else if (!hasInput)
                const AppStatePanel(
                  icon: Icons.edit_note_outlined,
                  title: '尚未输入诗文',
                  message: '可在上方输入多行诗句与中文标点，选择文体与严格度后开始校验。',
                )
              else if (_report == null)
                AppStatePanel(
                  icon: Icons.play_circle_outline,
                  title: '尚未开始校验',
                  message:
                      '当前输入 ${_inputStats(text).sentenceCount} 句、${_inputStats(text).characterCount} 字，确认文体与严格度后开始校验。',
                  actionLabel: '开始校验',
                  onAction: _runValidation,
                )
              else ...[
                if (_reportStale) ...[
                  InlineNotice(
                    icon: Icons.update_outlined,
                    message: '文本已修改，当前报告仍基于旧输入。请重新校验后再查看或导出。',
                    foreground: AppPalette.warning,
                    background: AppPalette.warningSoft,
                    actionLabel: '重新校验',
                    onAction: _runValidation,
                  ),
                  const SizedBox(height: 16),
                ],
                ..._buildReport(context, _report!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGenreSelector(BuildContext context) {
    final matrix = widget.featureMatrix;
    final shi = matrix.genre('shi');
    final ci = matrix.genre('ci');
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '校验文体',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Tooltip(
              message: shi.scope,
              child: ChoiceChip(
                key: const Key('genre-shi'),
                label: Text(shi.label),
                selected: _selectedGenre == Genre.shi,
                onSelected: _loading ? null : (_) => _selectGenre(Genre.shi),
              ),
            ),
            Tooltip(
              message: ci.scope,
              child: ChoiceChip(
                key: const Key('genre-ci'),
                label: Text(ci.label),
                selected: _selectedGenre == Genre.ci,
                onSelected: _loading ? null : (_) => _selectGenre(Genre.ci),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _selectedGenre == Genre.ci
              ? '按内置词谱逐句匹配词牌、格体、平仄与韵位。'
              : '按五/七言绝句、律诗的近体格律判断。',
          key: const Key('validation-genre-hint'),
          style: theme.textTheme.labelMedium?.copyWith(
            color: AppPalette.mutedInk,
          ),
        ),
      ],
    );
  }

  Widget _buildControls(BuildContext context) {
    final theme = Theme.of(context);
    final stats = _inputStats(_textController.text);
    final hasInput = _textController.text.trim().isNotEmpty;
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
          TextField(
            key: const Key('validation-text-field'),
            controller: _textController,
            minLines: 4,
            maxLines: 9,
            onChanged: _onTextChanged,
            decoration: const InputDecoration(
              labelText: '诗文原文',
              hintText: '粘贴或输入一首诗、词或残句',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${stats.sentenceCount} 句 · ${stats.characterCount} 字',
            key: const Key('validation-stats'),
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '校验严格度',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final profile in ValidationProfile.values)
                ChoiceChip(
                  key: Key('profile-${profile.wireValue}'),
                  label: Text('${profile.label} ${profile.wireValue}'),
                  selected: profile == _selectedProfile,
                  onSelected: _loading ? null : (_) => _selectProfile(profile),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                key: const Key('validate-submit-button'),
                onPressed: _loading || !hasInput ? null : _runValidation,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('校验'),
              ),
              TextButton.icon(
                key: const Key('clear-editor-button'),
                onPressed: _loading ? null : _clearEditor,
                icon: const Icon(Icons.clear_outlined),
                label: const Text('清空'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildReport(BuildContext context, ValidationReport report) {
    final polyphoneHints = _collectPolyphoneHints(report);
    return [
      _buildSummary(context, report),
      if (widget.exportService != null) ...[
        const SizedBox(height: 16),
        _buildExportControls(context, report),
      ],
      const SizedBox(height: 22),
      _buildLines(context, report),
      if (polyphoneHints.isNotEmpty) ...[
        const SizedBox(height: 22),
        _buildPolyphoneHints(context, polyphoneHints),
      ],
      const SizedBox(height: 22),
      _buildSelectedChar(context, report),
      const SizedBox(height: 22),
      _buildPolyphoneCandidates(context, report),
      const SizedBox(height: 22),
      _buildIssues(context, report),
      const SizedBox(height: 22),
      _buildReadingPaths(context, report),
      const SizedBox(height: 22),
      _buildCandidateSummary(context, report),
      const SizedBox(height: 22),
      _buildDatasetAndSources(context, report),
    ];
  }

  Widget _buildExportControls(BuildContext context, ValidationReport report) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '导出与分享',
          subtitle: '导出内容包含版本、来源与结构化结果；分享直接复用导出文本并经过密钥脱敏。',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final format in ReportExportFormat.values)
              ChoiceChip(
                key: Key(
                  'export-format-${format == ReportExportFormat.json ? 'json' : 'txt'}',
                ),
                label: Text(format.label),
                selected: _exportFormat == format,
                onSelected: (_) => setState(() {
                  _exportFormat = format;
                  _exportPreview = null;
                  _exportStatus = null;
                  _exportError = null;
                }),
              ),
            Tooltip(
              message: '导出 ${_exportFormat.label} 校验报告',
              child: OutlinedButton.icon(
                key: const Key('export-report-button'),
                onPressed: () => _exportReport(report),
                icon: const Icon(Icons.file_download_outlined),
                label: Text('导出 ${_exportFormat.label}'),
              ),
            ),
            Tooltip(
              message: '分享当前 ${_exportFormat.label} 导出文本',
              child: FilledButton.icon(
                key: const Key('share-report-button'),
                onPressed: () => _shareReport(report),
                icon: const Icon(Icons.share_outlined),
                label: const Text('分享'),
              ),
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
        if (_exportStatus != null) ...[
          const SizedBox(height: 10),
          InlineNotice(
            icon: Icons.check_circle_outline,
            message: _exportStatus!,
            foreground: AppPalette.success,
            background: AppPalette.successSoft,
          ),
        ],
        if (_exportPreview != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppPalette.paper,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppPalette.border),
            ),
            child: SelectableText(
              _exportPreview!,
              key: const Key('report-export-preview'),
              style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummary(BuildContext context, ValidationReport report) {
    final theme = Theme.of(context);
    final visual = _visualForValidationStatus(report.status);
    final recognized = report.recognized;
    return Container(
      key: const Key('validation-report-header'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusBadge(
                key: const Key('report-status-badge'),
                label: visual.label,
                icon: visual.icon,
                foreground: visual.foreground,
                background: visual.background,
              ),
              _MetaPill(label: '严格度', value: report.profile.label),
              if (recognized != null)
                _MetaPill(label: '识别', value: recognized.form),
              if (recognized?.variantId != null)
                _MetaPill(label: '格体 ID', value: recognized!.variantId!),
              if (recognized?.standard != null)
                _MetaPill(label: '标准', value: recognized!.standard!),
              if (recognized != null && recognized.confidence != null)
                _MetaPill(
                  label: '置信度',
                  value:
                      '${(recognized.confidence! * 100).toStringAsFixed(0)}%',
                ),
              _MetaPill(
                label: '数据集',
                value:
                    '${report.datasetVersion.id} @ ${report.datasetVersion.version}',
              ),
            ],
          ),
          if (report.explain != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('report-explain'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppPalette.infoSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppPalette.info.withAlpha(64)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '报告解释',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: AppPalette.info,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    report.explain!,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLines(BuildContext context, ValidationReport report) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '逐句与逐字',
          subtitle: '点击任意字查看读音、韵部和多音候选；颜色同时配合文字与图标表达状态。',
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            children: [
              for (var index = 0; index < report.lines.length; index++) ...[
                _buildLine(context, report, report.lines[index]),
                if (index != report.lines.length - 1) const Divider(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLine(
    BuildContext context,
    ValidationReport report,
    ValidationLine line,
  ) {
    final theme = Theme.of(context);
    final chars = _charDataFor(line);
    final rhymeFoot = chars.isEmpty ? null : chars.last;
    final isRhymeFoot =
        rhymeFoot != null &&
        _isRhymeFoot(report, line, rhymeFoot.index, chars.length);
    final rhymeLabel = _rhymeLabelFor(line, rhymeFoot, isRhymeFoot);
    final lineIssues = report.issues
        .where((issue) => issue.line == line.index)
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '第 ${line.index} 句',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(line.text, style: theme.textTheme.bodyLarge),
              if (rhymeLabel != null)
                _MetaPill(
                  label: '韵脚',
                  value: rhymeFoot != null && rhymeFoot.char.isNotEmpty
                      ? '${rhymeFoot.char} · $rhymeLabel'
                      : rhymeLabel,
                ),
              if (lineIssues.isNotEmpty)
                Text(
                  '问题 ${lineIssues.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppPalette.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final charData in chars)
                _buildCharTile(context, report, line.index, charData),
            ],
          ),
          if (line.rhymeGroup != null && line.rhymeGroup != line.rhyme) ...[
            const SizedBox(height: 8),
            Text(
              '词韵分组：${line.rhymeGroup}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.mutedInk,
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _isRhymeFoot(
    ValidationReport report,
    ValidationLine line,
    int charIndex,
    int charCount,
  ) {
    if (charCount <= 0 || charIndex != charCount - 1) {
      return false;
    }
    if (line.rhyme != null || line.rhymeGroup != null) {
      return true;
    }
    final hasRhymeIssue = report.issues.any(
      (issue) =>
          issue.line == line.index &&
          issue.charIndex == charIndex &&
          (issue.ruleType == 'rhyme' || issue.ruleId.contains('rhyme')),
    );
    if (hasRhymeIssue) {
      return true;
    }
    final genre = report.recognized?.genre;
    if (genre == Genre.shi) {
      return line.index.isEven;
    }
    final chars = _charDataFor(line);
    if (chars.isEmpty) {
      return false;
    }
    final footRhymes = <String>{
      for (final candidate in chars.last.candidates)
        if (candidate.rhyme != null && candidate.rhyme!.trim().isNotEmpty)
          candidate.rhyme!.trim(),
    };
    if (footRhymes.isEmpty) {
      return false;
    }
    final otherRhymes = <String>{};
    for (final other in report.lines) {
      if (other.index == line.index) {
        continue;
      }
      if (other.rhyme != null && other.rhyme!.trim().isNotEmpty) {
        otherRhymes.add(other.rhyme!.trim());
      }
      for (final item in _charDataFor(other)) {
        for (final candidate in item.candidates) {
          final rhyme = candidate.rhyme?.trim();
          if (rhyme != null && rhyme.isNotEmpty) {
            otherRhymes.add(rhyme);
          }
        }
      }
    }
    if (footRhymes.intersection(otherRhymes).isNotEmpty) {
      return true;
    }
    if (genre == null ||
        genre == Genre.auto ||
        genre == Genre.qu ||
        genre == Genre.duilian) {
      return line.index.isEven;
    }
    return false;
  }

  String? _rhymeLabelFor(
    ValidationLine line,
    _CharTileData? foot,
    bool isRhymeFoot,
  ) {
    if (line.rhyme != null && line.rhyme!.trim().isNotEmpty) {
      return line.rhyme!.trim();
    }
    if (!isRhymeFoot || foot == null) {
      return null;
    }
    final readings = _uniquePolyphoneReadings(foot.candidates);
    final rhymes = <String>[];
    for (final reading in readings) {
      final rhyme = reading.rhyme?.trim();
      if (rhyme != null && rhyme.isNotEmpty && !rhymes.contains(rhyme)) {
        rhymes.add(rhyme);
      }
    }
    if (rhymes.isNotEmpty) {
      return rhymes.join(' / ');
    }
    final fallback = foot.rhyme?.trim();
    if (fallback != null && fallback.isNotEmpty) {
      return fallback;
    }
    return line.rhymeGroup;
  }

  List<CharCandidate> _uniquePolyphoneReadings(List<CharCandidate> candidates) {
    final readings = <CharCandidate>[];
    final seen = <String>{};
    for (final candidate in candidates) {
      if (candidate.tone != Tone.flat &&
          candidate.tone != Tone.oblique &&
          candidate.tone != Tone.entering) {
        continue;
      }
      final key =
          '${candidate.tone.wireValue}|${candidate.pinyin}|${candidate.rhyme ?? ''}';
      if (seen.add(key)) {
        readings.add(candidate);
      }
    }
    return readings;
  }

  List<String> _collectPolyphoneHints(ValidationReport report) {
    final notes = <String>[];
    for (final line in report.lines) {
      final chars = _charDataFor(line);
      for (final data in chars) {
        final readings = _uniquePolyphoneReadings(data.candidates);
        final hasFlat = readings.any((item) => item.tone == Tone.flat);
        final hasOblique = readings.any(
          (item) => item.tone == Tone.oblique || item.tone == Tone.entering,
        );
        if (!hasFlat || !hasOblique) {
          continue;
        }
        final isFoot = _isRhymeFoot(report, line, data.index, chars.length);
        final rhymes = <String>[];
        for (final reading in readings) {
          final rhyme = reading.rhyme?.trim();
          if (rhyme != null && rhyme.isNotEmpty && !rhymes.contains(rhyme)) {
            rhymes.add(rhyme);
          }
        }
        if (isFoot && rhymes.length > 1) {
          final details = readings
              .map(
                (item) =>
                    '${item.pinyin}（${item.tone.wireValue}声，${item.rhyme ?? '韵部未提供'}）',
              )
              .join('、');
          notes.add(
            '韵脚“${data.char}”（第 ${line.index} 句第 ${data.index + 1} 字）是多音字，请自行核查：$details。',
          );
        } else if (isFoot) {
          notes.add(
            '韵脚“${data.char}”（第 ${line.index} 句第 ${data.index + 1} 字）是多音字，请自行核查。',
          );
        } else {
          notes.add(
            '第 ${line.index} 句第 ${data.index + 1} 字“${data.char}”是多音字，请自行核查。',
          );
        }
      }
    }
    return notes;
  }

  Widget _buildPolyphoneHints(BuildContext context, List<String> notes) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: '多音字提示'),
        const SizedBox(height: 10),
        Container(
          key: const Key('polyphone-hints'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppPalette.warning.withAlpha(96)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < notes.length; index++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: index == notes.length - 1 ? 0 : 6,
                  ),
                  child: Text(
                    '· ${notes[index]}',
                    key: Key('polyphone-hint-$index'),
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCharTile(
    BuildContext context,
    ValidationReport report,
    int lineIndex,
    _CharTileData data,
  ) {
    final theme = Theme.of(context);
    final issue = _issueForChar(report, lineIndex, data.index);
    final issueCount = _issueCountForChar(report, lineIndex, data.index);
    final visual = _visualForChar(issue, data);
    final selected =
        _selectedLine == lineIndex && _selectedCharIndex == data.index;
    final semantics = [
      '第 $lineIndex 句第 ${data.index + 1} 字',
      data.char,
      '平仄 ${data.tone.wireValue}',
      visual.label,
      if (data.pinyin != null) '拼音 ${data.pinyin}',
      if (data.candidates.isNotEmpty) '多音候选 ${data.candidates.length} 个',
      if (issueCount > 1) '共 $issueCount 条问题',
    ].join('，');

    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      child: InkWell(
        key: Key('char-tile-$lineIndex-${data.index}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () =>
            _selectChar(lineIndex, data.index, issueId: issue?.issueId),
        child: ExcludeSemantics(
          child: Container(
            key: _charKeyFor(lineIndex, data.index),
            constraints: const BoxConstraints(minWidth: 66),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? AppPalette.primarySoft : visual.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? AppPalette.primary : visual.foreground,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.char,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  data.tone.wireValue,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: visual.foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(visual.icon, size: 13, color: visual.foreground),
                    const SizedBox(width: 3),
                    Text(
                      visual.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: visual.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                if (data.candidates.isNotEmpty)
                  Text(
                    '${data.candidates.length} 个候选',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppPalette.warning,
                    ),
                  ),
                if (issueCount > 1)
                  Text(
                    '$issueCount 条',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppPalette.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedChar(BuildContext context, ValidationReport report) {
    final selectedLine = _selectedLine;
    final selectedIndex = _selectedCharIndex;
    if (selectedLine == null || selectedIndex == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(title: '逐字详情', subtitle: '点击上方任意字后，在这里查看读音、韵部、规则与候选。'),
        ],
      );
    }

    ValidationLine? line;
    for (final item in report.lines) {
      if (item.index == selectedLine) {
        line = item;
        break;
      }
    }
    if (line == null) {
      return const SizedBox.shrink();
    }

    _CharTileData? data;
    for (final item in _charDataFor(line)) {
      if (item.index == selectedIndex) {
        data = item;
        break;
      }
    }
    if (data == null) {
      return const SizedBox.shrink();
    }

    final issues = report.issues
        .where(
          (issue) =>
              issue.line == selectedLine && issue.charIndex == selectedIndex,
        )
        .toList();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: '逐字详情',
          subtitle: '第 $selectedLine 句第 ${selectedIndex + 1} 字“${data.char}”',
        ),
        const SizedBox(height: 10),
        Container(
          key: const Key('char-detail-panel'),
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
                children: [
                  _MetaPill(label: '原字', value: data.char),
                  _MetaPill(label: '平仄', value: data.tone.wireValue),
                  _MetaPill(label: '拼音', value: data.pinyin ?? '未提供'),
                  _MetaPill(label: '韵部', value: data.rhyme ?? '未提供'),
                  _MetaPill(
                    label: 'ok',
                    value: data.ok == null
                        ? '未提供'
                        : '${data.ok} · ${data.ok! ? '满足' : '不满足'}',
                  ),
                ],
              ),
              if (issues.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final issue in issues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${issue.ruleId}：${issue.message}',
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 12),
                Text(
                  '该字没有关联问题。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                ),
              ],
              if (data.candidates.isEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '该字暂无多音候选。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                ),
              ] else ...[
                const SizedBox(height: 12),
                Text(
                  '候选读音',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                for (final candidate in data.candidates)
                  _CandidateDetailRow(
                    key: Key('char-candidate-${candidate.pinyin}'),
                    candidate: candidate,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPolyphoneCandidates(
    BuildContext context,
    ValidationReport report,
  ) {
    final entries = <_PolyphoneEntry>[];
    for (final line in report.lines) {
      for (final charData in _charDataFor(line)) {
        if (charData.candidates.isNotEmpty) {
          entries.add(_PolyphoneEntry(line: line.index, data: charData));
        }
      }
    }

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: '多音字候选', subtitle: '未确认的读音路径不会被静默视为通过。'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppPalette.border),
          ),
          child: entries.isEmpty
              ? Text(
                  '本报告没有多音字候选。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < entries.length; index++) ...[
                      Text(
                        '第 ${entries[index].line} 句 · ${entries[index].data.char}（当前 ${entries[index].data.tone.wireValue}）',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final candidate
                              in entries[index].data.candidates)
                            _CandidateSummary(candidate: candidate),
                        ],
                      ),
                      if (index != entries.length - 1)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildIssues(BuildContext context, ValidationReport report) {
    final visibleIssues = _issueFilter == null
        ? report.issues
        : report.issues
              .where((issue) => issue.severity == _issueFilter)
              .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: '问题列表',
          subtitle: report.issues.isEmpty
              ? '当前报告没有发现问题。'
              : '共 ${report.issues.length} 条，包含位置、规则编号、严重级别、期望/实际与来源。',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('issue-filter-all'),
              label: Text('全部 ${report.issues.length}'),
              selected: _issueFilter == null,
              onSelected: (_) => setState(() => _issueFilter = null),
            ),
            for (final severity in Severity.values)
              ChoiceChip(
                key: Key('issue-filter-${severity.wireValue}'),
                label: Text(
                  '${severity.wireValue} '
                  '${report.issues.where((issue) => issue.severity == severity).length}',
                ),
                selected: _issueFilter == severity,
                onSelected: (_) => setState(() => _issueFilter = severity),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppPalette.border),
          ),
          child: visibleIssues.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(18),
                  child: Text(
                    report.issues.isEmpty ? '全部适用规则通过。' : '当前筛选下没有问题。',
                  ),
                )
              : Column(
                  children: [
                    for (
                      var index = 0;
                      index < visibleIssues.length;
                      index++
                    ) ...[
                      _IssueRow(
                        key: Key('issue-${visibleIssues[index].issueId}'),
                        issue: visibleIssues[index],
                        selected:
                            _selectedIssueId == visibleIssues[index].issueId,
                        onLocate:
                            visibleIssues[index].line != null &&
                                visibleIssues[index].charIndex != null
                            ? () => _selectChar(
                                visibleIssues[index].line!,
                                visibleIssues[index].charIndex!,
                                issueId: visibleIssues[index].issueId,
                                shouldScroll: true,
                              )
                            : null,
                      ),
                      if (index != visibleIssues.length - 1) const Divider(),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildReadingPaths(BuildContext context, ValidationReport report) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '读音路径对比',
          subtitle: '并列保留可行、无效或待确认路径，展示得分、选择摘要和关联问题。',
        ),
        const SizedBox(height: 10),
        if (report.readingPaths.isEmpty)
          const AppStatePanel(
            icon: Icons.route_outlined,
            title: '没有读音路径',
            message: '当前报告未返回 reading_paths。',
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final canUseColumns =
                  constraints.maxWidth >= 820 &&
                  report.readingPaths.length >= 2;
              if (canUseColumns) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (
                      var index = 0;
                      index < report.readingPaths.length;
                      index++
                    ) ...[
                      Expanded(
                        child: _PathPanel(path: report.readingPaths[index]),
                      ),
                      if (index != report.readingPaths.length - 1)
                        const SizedBox(width: 12),
                    ],
                  ],
                );
              }
              return Column(
                children: [
                  for (
                    var index = 0;
                    index < report.readingPaths.length;
                    index++
                  ) ...[
                    _PathPanel(path: report.readingPaths[index]),
                    if (index != report.readingPaths.length - 1)
                      const SizedBox(height: 12),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildCandidateSummary(BuildContext context, ValidationReport report) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: '识别候选', subtitle: '展示每个候选的得分、命中条件与冲突条件。'),
        const SizedBox(height: 10),
        if (report.candidates.isEmpty)
          Text(
            '没有候选项。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppPalette.mutedInk,
            ),
          )
        else
          for (final candidate in report.candidates)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppPalette.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${candidate.form} · ${(candidate.score * 100).toStringAsFixed(0)}%',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (candidate.variantId != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        candidate.variantId!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppPalette.mutedInk,
                        ),
                      ),
                    ],
                    if (candidate.matched.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('命中：${candidate.matched.join('；')}'),
                    ],
                    if (candidate.conflicts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '冲突：${candidate.conflicts.join('；')}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppPalette.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildDatasetAndSources(
    BuildContext context,
    ValidationReport report,
  ) {
    final theme = Theme.of(context);
    final dataset = report.datasetVersion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '数据版本与来源',
          subtitle: '报告必须记录数据集版本及所有引用来源，保证结果可复现。',
        ),
        const SizedBox(height: 10),
        Container(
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
                children: [
                  _MetaPill(label: '数据集 ID', value: dataset.id),
                  _MetaPill(label: '版本', value: dataset.version),
                  _MetaPill(
                    label: '数据契约',
                    value: dataset.schemaVersion ?? '未提供',
                  ),
                  if (dataset.checksum != null)
                    _MetaPill(label: '校验和', value: dataset.checksum!),
                  if (report.reportId != null)
                    _MetaPill(label: '报告 ID', value: report.reportId!),
                  if (report.generatedAt != null)
                    _MetaPill(label: '生成时间', value: report.generatedAt!),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 14),
              Text(
                '引用来源 ${report.sources.length} 项',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (report.sources.isEmpty)
                Text(
                  '报告未列出 sources。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppPalette.mutedInk,
                  ),
                )
              else
                for (var index = 0; index < report.sources.length; index++) ...[
                  _SourceRow(source: report.sources[index]),
                  if (index != report.sources.length - 1)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Divider(),
                    ),
                ],
            ],
          ),
        ),
      ],
    );
  }

  List<_CharTileData> _charDataFor(ValidationLine line) {
    final glyphs = line.text.runes
        .map(String.fromCharCode)
        .toList(growable: false);
    final count = glyphs.length >= line.tones.length
        ? glyphs.length
        : line.tones.length;
    return List<_CharTileData>.generate(count, (index) {
      ValidationChar? detail;
      for (final item in line.chars) {
        if (item.index == index) {
          detail = item;
          break;
        }
      }
      return _CharTileData(
        index: index,
        char: detail?.char ?? (index < glyphs.length ? glyphs[index] : ''),
        tone:
            detail?.tone ??
            (index < line.tones.length ? line.tones[index] : Tone.unknown),
        pinyin: detail?.pinyin,
        rhyme: detail?.rhyme,
        ok: detail?.ok,
        candidates: detail?.candidates ?? const [],
      );
    });
  }

  Issue? _issueForChar(ValidationReport report, int line, int charIndex) {
    Issue? selected;
    for (final issue in report.issues) {
      if (issue.line != line || issue.charIndex != charIndex) {
        continue;
      }
      if (selected == null || _issueRank(issue) < _issueRank(selected)) {
        selected = issue;
      }
    }
    return selected;
  }

  int _issueCountForChar(ValidationReport report, int line, int charIndex) {
    return report.issues
        .where((issue) => issue.line == line && issue.charIndex == charIndex)
        .length;
  }

  int _issueRank(Issue issue) {
    if (issue.status == IssueStatus.pending) {
      return 0;
    }
    if (issue.severity == Severity.error) {
      return 1;
    }
    if (issue.severity == Severity.warning) {
      return 2;
    }
    return 3;
  }

  _BadgeVisual _visualForValidationStatus(ValidationStatus status) {
    switch (status) {
      case ValidationStatus.pass:
        return const _BadgeVisual(
          label: '通过',
          icon: Icons.check_circle_outline,
          foreground: AppPalette.success,
          background: AppPalette.successSoft,
        );
      case ValidationStatus.fail:
        return const _BadgeVisual(
          label: '不通过',
          icon: Icons.cancel_outlined,
          foreground: AppPalette.error,
          background: AppPalette.errorSoft,
        );
      case ValidationStatus.pending:
        return const _BadgeVisual(
          label: '待确认',
          icon: Icons.help_outline,
          foreground: AppPalette.warning,
          background: AppPalette.warningSoft,
        );
    }
  }

  _BadgeVisual _visualForChar(Issue? issue, _CharTileData data) {
    if (issue != null) {
      if (issue.status == IssueStatus.pending) {
        return const _BadgeVisual(
          label: '待确认',
          icon: Icons.help_outline,
          foreground: AppPalette.warning,
          background: AppPalette.warningSoft,
        );
      }
      if (issue.severity == Severity.error) {
        return const _BadgeVisual(
          label: '不合律',
          icon: Icons.cancel_outlined,
          foreground: AppPalette.error,
          background: AppPalette.errorSoft,
        );
      }
      if (issue.severity == Severity.warning) {
        return const _BadgeVisual(
          label: '提示',
          icon: Icons.warning_amber_outlined,
          foreground: AppPalette.warning,
          background: AppPalette.warningSoft,
        );
      }
      return const _BadgeVisual(
        label: '信息',
        icon: Icons.info_outline,
        foreground: AppPalette.info,
        background: AppPalette.infoSoft,
      );
    }
    if (data.tone == Tone.unknown) {
      return const _BadgeVisual(
        label: '待确认',
        icon: Icons.help_outline,
        foreground: AppPalette.warning,
        background: AppPalette.warningSoft,
      );
    }
    if (data.ok == false) {
      return const _BadgeVisual(
        label: '不合律',
        icon: Icons.cancel_outlined,
        foreground: AppPalette.error,
        background: AppPalette.errorSoft,
      );
    }
    if (data.tone == Tone.flexible) {
      return const _BadgeVisual(
        label: '可平可仄',
        icon: Icons.swap_horiz,
        foreground: AppPalette.info,
        background: AppPalette.infoSoft,
      );
    }
    if (data.ok == true) {
      return const _BadgeVisual(
        label: '合律',
        icon: Icons.check_circle_outline,
        foreground: AppPalette.success,
        background: AppPalette.successSoft,
      );
    }
    return const _BadgeVisual(
      label: '未知',
      icon: Icons.remove_circle_outline,
      foreground: AppPalette.mutedInk,
      background: AppPalette.paper,
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text(
        '$label：$value',
        style: theme.textTheme.labelMedium?.copyWith(color: AppPalette.ink),
      ),
    );
  }
}

class _CharTileData {
  const _CharTileData({
    required this.index,
    required this.char,
    required this.tone,
    required this.candidates,
    this.pinyin,
    this.rhyme,
    this.ok,
  });

  final int index;
  final String char;
  final Tone tone;
  final String? pinyin;
  final String? rhyme;
  final bool? ok;
  final List<CharCandidate> candidates;
}

class _PolyphoneEntry {
  const _PolyphoneEntry({required this.line, required this.data});

  final int line;
  final _CharTileData data;
}

class _CandidateSummary extends StatelessWidget {
  const _CandidateSummary({required this.candidate});

  final CharCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final confidence = candidate.confidence == null
        ? ''
        : ' · ${(candidate.confidence! * 100).toStringAsFixed(0)}%';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text(
        '${candidate.tone.wireValue} · ${candidate.pinyin}'
        '${candidate.rhyme == null ? '' : ' · ${candidate.rhyme}'}'
        ' · ${candidate.sourceId}$confidence',
        style: theme.textTheme.labelMedium,
      ),
    );
  }
}

class _CandidateDetailRow extends StatelessWidget {
  const _CandidateDetailRow({super.key, required this.candidate});

  final CharCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            '${candidate.tone.wireValue}声 · ${candidate.pinyin}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text('韵部：${candidate.rhyme ?? '未提供'}'),
          Text('来源：${candidate.sourceId}'),
          Text(
            '置信度：${candidate.confidence == null ? '未提供' : '${(candidate.confidence! * 100).toStringAsFixed(0)}%'}',
          ),
        ],
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({
    super.key,
    required this.issue,
    this.selected = false,
    this.onLocate,
  });

  final Issue issue;
  final bool selected;
  final VoidCallback? onLocate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visual = _issueVisual(issue);
    final position = issue.line == null
        ? '全篇'
        : issue.charIndex == null
        ? '第 ${issue.line} 句'
        : '第 ${issue.line} 句第 ${issue.charIndex! + 1} 字';
    return GestureDetector(
      onTap: onLocate,
      behavior: HitTestBehavior.opaque,
      child: Container(
        color: selected ? AppPalette.primarySoft : Colors.transparent,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusBadge(
                  label: visual.label,
                  icon: visual.icon,
                  foreground: visual.foreground,
                  background: visual.background,
                ),
                Text(
                  position,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (onLocate != null)
                  TextButton(
                    key: Key('locate-issue-${issue.issueId}'),
                    onPressed: onLocate,
                    child: const Text('定位'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              issue.ruleId,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              issue.message,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text('规则类型：${issue.ruleType}'),
                Text('严重级别：${issue.severity.label}'),
                Text('期望：${issue.expected ?? '未提供'}'),
                Text('实际：${issue.actual ?? '未提供'}'),
                Text('问题状态：${issue.status?.label ?? '未提供'}'),
              ],
            ),
            if (issue.suggestion != null) ...[
              const SizedBox(height: 8),
              Text(
                '建议：${issue.suggestion}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppPalette.info,
                  height: 1.4,
                ),
              ),
            ],
            if (issue.source != null) ...[
              const SizedBox(height: 8),
              Text(
                '来源：${issue.source!.title ?? issue.source!.sourceId}'
                '（${issue.source!.version ?? '版本未提供'}，${issue.source!.license ?? '许可未提供'}）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppPalette.mutedInk,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  _BadgeVisual _issueVisual(Issue issue) {
    if (issue.status == IssueStatus.pending) {
      return const _BadgeVisual(
        label: '待确认',
        icon: Icons.help_outline,
        foreground: AppPalette.warning,
        background: AppPalette.warningSoft,
      );
    }
    switch (issue.severity) {
      case Severity.error:
        return const _BadgeVisual(
          label: '不通过',
          icon: Icons.cancel_outlined,
          foreground: AppPalette.error,
          background: AppPalette.errorSoft,
        );
      case Severity.warning:
        return const _BadgeVisual(
          label: '提示',
          icon: Icons.warning_amber_outlined,
          foreground: AppPalette.warning,
          background: AppPalette.warningSoft,
        );
      case Severity.info:
        return const _BadgeVisual(
          label: '信息',
          icon: Icons.info_outline,
          foreground: AppPalette.info,
          background: AppPalette.infoSoft,
        );
    }
  }
}

class _PathPanel extends StatelessWidget {
  const _PathPanel({required this.path});

  final ReadingPath path;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visual = _pathVisual(path.status);
    return Container(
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
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusBadge(
                label: visual.label,
                icon: visual.icon,
                foreground: visual.foreground,
                background: visual.background,
              ),
              Semantics(
                label: '读音路径得分',
                value: '${(path.score * 100).toStringAsFixed(0)}%',
                excludeSemantics: true,
                child: Text(
                  '得分 ${(path.score * 100).toStringAsFixed(0)}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            path.label ?? path.pathId,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (path.selection != null) ...[
            const SizedBox(height: 6),
            Text(
              path.selection!,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
          ],
          const SizedBox(height: 8),
          for (final char in path.chars)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '第 ${char.line} 句第 ${char.charIndex + 1} 字 '
                '${char.char}=${char.pinyin}（${char.tone.wireValue}'
                '${char.rhyme == null ? '' : '，${char.rhyme}'}）',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            path.violations.isEmpty
                ? '违规 0 条'
                : '违规 ${path.violations.length} 条：${path.violations.join('、')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: path.violations.isEmpty
                  ? AppPalette.mutedInk
                  : AppPalette.error,
            ),
          ),
        ],
      ),
    );
  }

  _BadgeVisual _pathVisual(PathStatus status) {
    switch (status) {
      case PathStatus.valid:
        return const _BadgeVisual(
          label: '可行',
          icon: Icons.check_circle_outline,
          foreground: AppPalette.success,
          background: AppPalette.successSoft,
        );
      case PathStatus.invalid:
        return const _BadgeVisual(
          label: '不合律',
          icon: Icons.cancel_outlined,
          foreground: AppPalette.error,
          background: AppPalette.errorSoft,
        );
      case PathStatus.pending:
        return const _BadgeVisual(
          label: '待确认',
          icon: Icons.help_outline,
          foreground: AppPalette.warning,
          background: AppPalette.warningSoft,
        );
    }
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source});

  final SourceRef source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          source.title ?? source.sourceId,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text('ID：${source.sourceId}'),
            Text('版本：${source.version ?? '未提供'}'),
            Text('许可：${source.license ?? '未提供'}'),
            if (source.snapshot != null) Text('快照：${source.snapshot}'),
            if (source.url != null) Text('URL：${source.url}'),
          ],
        ),
      ],
    );
  }
}

class _BadgeVisual {
  const _BadgeVisual({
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

class _InputStats {
  const _InputStats({
    required this.sentenceCount,
    required this.characterCount,
  });

  final int sentenceCount;
  final int characterCount;
}

_InputStats _inputStats(String text) {
  final characterCount = text.runes.where(_isHanRune).length;
  final segments = text.split(RegExp(r'[，,。！？!?；;、\r\n]+'));
  final sentenceCount = segments
      .where((segment) => segment.runes.any(_isHanRune))
      .length;
  return _InputStats(
    sentenceCount: sentenceCount,
    characterCount: characterCount,
  );
}

bool _isHanRune(int rune) {
  return (rune >= 0x3400 && rune <= 0x4DBF) ||
      (rune >= 0x4E00 && rune <= 0x9FFF) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0x20000 && rune <= 0x2EBEF) ||
      (rune >= 0x30000 && rune <= 0x323AF);
}
