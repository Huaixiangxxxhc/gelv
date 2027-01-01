import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import 'spectra_models.dart';
import 'tone_pattern_text.dart';

class SpectrumDetailPage extends StatefulWidget {
  const SpectrumDetailPage({super.key, required this.book, required this.tune});

  final SpectrumBook book;
  final SpectrumTune tune;

  @override
  State<SpectrumDetailPage> createState() => _SpectrumDetailPageState();
}

class _SpectrumDetailPageState extends State<SpectrumDetailPage> {
  late String _viewedVariantId;
  late String _baseVariantId;
  late String _targetVariantId;

  @override
  void initState() {
    super.initState();
    final variants = widget.tune.variants;
    if (variants.isEmpty) {
      _viewedVariantId = '';
      _baseVariantId = '';
      _targetVariantId = '';
      return;
    }
    final standard = variants.firstWhere(
      (variant) => variant.isStandard,
      orElse: () => variants.first,
    );
    final target = variants.firstWhere(
      (variant) => variant.id != standard.id,
      orElse: () => standard,
    );
    _viewedVariantId = standard.id;
    _baseVariantId = standard.id;
    _targetVariantId = target.id;
  }

  SpectrumVariant? _variantById(String id) {
    for (final variant in widget.tune.variants) {
      if (variant.id == id) {
        return variant;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final variants = widget.tune.variants;
    final viewed = _variantById(_viewedVariantId);
    return Scaffold(
      appBar: AppBar(title: Text('${widget.tune.name} · 词谱详情')),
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
                    title: widget.tune.name,
                    subtitle:
                        '${widget.book.name} · ${widget.book.edition} · ${widget.tune.category}',
                  ),
                  const SizedBox(height: 14),
                  _buildMetadata(context),
                  const SizedBox(height: 20),
                  if (variants.isEmpty)
                    const AppStatePanel(
                      icon: Icons.inbox_outlined,
                      title: '暂无格体数据',
                      message: '该词牌尚未收录可用格体。',
                    )
                  else ...[
                    _buildVariantSelector(context, variants),
                    const SizedBox(height: 14),
                    if (viewed != null) _buildViewedVariant(context, viewed),
                    const SizedBox(height: 24),
                    _buildComparison(context),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetadata(BuildContext context) {
    final theme = Theme.of(context);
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
            children: [
              _MetaChip(label: '谱书', value: widget.book.name),
              _MetaChip(
                label: '年代',
                value: '${widget.book.dynasty} · ${widget.book.year}',
              ),
              _MetaChip(label: '来源', value: widget.book.sourceId),
              _MetaChip(label: '许可', value: widget.book.license),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '别名：${widget.tune.aliases.isEmpty ? '无' : widget.tune.aliases.join('、')}',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 4),
          Text(
            '分类：${widget.tune.category} · 共 ${widget.tune.variants.length} 个格体',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVariantSelector(
    BuildContext context,
    List<SpectrumVariant> variants,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading(title: '格体列表', subtitle: '正体与又一体独立编号，可切换查看逐句句型。'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final variant in variants)
              ChoiceChip(
                key: Key('variant-view-${variant.id}'),
                label: Text(
                  '${variant.name} · ${variant.lineCount}句/${variant.charCount}字',
                ),
                selected: variant.id == _viewedVariantId,
                onSelected: (_) {
                  setState(() => _viewedVariantId = variant.id);
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildViewedVariant(BuildContext context, SpectrumVariant variant) {
    final theme = Theme.of(context);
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
              Text(
                variant.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              _MetaChip(label: '类型', value: variant.isStandard ? '正体' : '又一体'),
              _MetaChip(label: '片数', value: '${variant.sections}'),
              _MetaChip(label: '句数', value: '${variant.lineCount}'),
              _MetaChip(label: '字数', value: '${variant.charCount}'),
              _MetaChip(label: '韵情', value: variant.rhymeType),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '格体 ID：${variant.id}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          if (variant.exampleWorks.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('例词：${variant.exampleWorks.join('；')}'),
          ],
          if (variant.notes != null) ...[
            const SizedBox(height: 6),
            Text(
              '说明：${variant.notes}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.mutedInk,
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 12),
          for (final line in variant.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SpectrumLineView(line: line),
            ),
        ],
      ),
    );
  }

  Widget _buildComparison(BuildContext context) {
    final base = _variantById(_baseVariantId);
    final target = _variantById(_targetVariantId);
    if (base == null || target == null) {
      return const SizedBox.shrink();
    }
    final maxLines = base.lines.length >= target.lines.length
        ? base.lines.length
        : target.lines.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          title: '变格对比',
          subtitle: '选择基准体与对照体，比较句数、字数、片数及逐句句型。',
        ),
        const SizedBox(height: 10),
        _buildCompareSelector(context, label: '基准', isBase: true),
        const SizedBox(height: 8),
        _buildCompareSelector(context, label: '对照', isBase: false),
        const SizedBox(height: 12),
        Container(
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
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MetaChip(
                    label: '句数',
                    value:
                        '${base.lineCount} → ${target.lineCount}（${_delta(base.lineCount, target.lineCount)}）',
                  ),
                  _MetaChip(
                    label: '字数',
                    value:
                        '${base.charCount} → ${target.charCount}（${_delta(base.charCount, target.charCount)}）',
                  ),
                  _MetaChip(
                    label: '片数',
                    value:
                        '${base.sections} → ${target.sections}（${_delta(base.sections, target.sections)}）',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),
              for (var index = 0; index < maxLines; index++) ...[
                _ComparisonLineRow(
                  index: index,
                  base: index < base.lines.length ? base.lines[index] : null,
                  target: index < target.lines.length
                      ? target.lines[index]
                      : null,
                ),
                if (index != maxLines - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Divider(),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompareSelector(
    BuildContext context, {
    required String label,
    required bool isBase,
  }) {
    final selectedId = isBase ? _baseVariantId : _targetVariantId;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        for (final variant in widget.tune.variants)
          ChoiceChip(
            key: Key('compare-${isBase ? 'base' : 'target'}-${variant.id}'),
            label: Text(variant.name),
            selected: variant.id == selectedId,
            onSelected: (_) {
              setState(() {
                if (isBase) {
                  _baseVariantId = variant.id;
                } else {
                  _targetVariantId = variant.id;
                }
              });
            },
          ),
      ],
    );
  }
}

class _SpectrumLineView extends StatelessWidget {
  const _SpectrumLineView({required this.line});

  final SpectrumLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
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
        TonePatternText(
          pattern: line.pattern,
          style: theme.textTheme.bodyLarge,
        ),
        _MetaChip(label: '片', value: '${line.section}'),
        if (line.rhyme != null)
          _MetaChip(
            label: '韵',
            value:
                '${line.rhyme!.group}'
                '${line.rhyme!.positions.isEmpty ? '' : ' @${line.rhyme!.positions.map((position) => position + 1).join(',')}'}',
          ),
      ],
    );
  }
}

class _ComparisonLineRow extends StatelessWidget {
  const _ComparisonLineRow({
    required this.index,
    required this.base,
    required this.target,
  });

  final int index;
  final SpectrumLine? base;
  final SpectrumLine? target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _status();
    return LayoutBuilder(
      builder: (context, constraints) {
        final baseView = _PatternPanel(
          label: '基准',
          pattern: base?.pattern ?? '—',
          detail: base == null ? '此句不存在' : _lineDetail(base!),
        );
        final targetView = _PatternPanel(
          label: '对照',
          pattern: target?.pattern ?? '—',
          detail: target == null ? '此句不存在' : _lineDetail(target!),
        );
        final header = Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '第 ${index + 1} 句',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: status.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: status.foreground),
              ),
              child: Text(
                status.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: status.foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        );
        if (constraints.maxWidth >= 700) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: baseView),
                  const SizedBox(width: 12),
                  Expanded(child: targetView),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 8),
            baseView,
            const SizedBox(height: 8),
            targetView,
          ],
        );
      },
    );
  }

  _CompareVisual _status() {
    if (base == null) {
      return const _CompareVisual(
        label: '仅对照有',
        foreground: AppPalette.info,
        background: AppPalette.infoSoft,
      );
    }
    if (target == null) {
      return const _CompareVisual(
        label: '仅基准有',
        foreground: AppPalette.warning,
        background: AppPalette.warningSoft,
      );
    }
    final samePattern =
        base!.pattern == target!.pattern &&
        _sameStrings(base!.slots, target!.slots) &&
        _sameRhyme(base!.rhyme, target!.rhyme);
    if (samePattern) {
      return const _CompareVisual(
        label: '句型相同',
        foreground: AppPalette.success,
        background: AppPalette.successSoft,
      );
    }
    return const _CompareVisual(
      label: '句型/格律不同',
      foreground: AppPalette.error,
      background: AppPalette.errorSoft,
    );
  }

  String _lineDetail(SpectrumLine line) {
    final rhyme = line.rhyme == null
        ? '无韵位约束'
        : '${line.rhyme!.type}韵 · ${line.rhyme!.group}';
    return '片 ${line.section} · 平仄 ${line.slots.join()} · $rhyme';
  }
}

class _PatternPanel extends StatelessWidget {
  const _PatternPanel({
    required this.label,
    required this.pattern,
    required this.detail,
  });

  final String label;
  final String pattern;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppPalette.mutedInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          TonePatternText(pattern: pattern, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(detail, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text(
        '$label：$value',
        style: Theme.of(context).textTheme.labelMedium,
      ),
    );
  }
}

class _CompareVisual {
  const _CompareVisual({
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;
}

bool _sameStrings(List<String> left, List<String> right) {
  if (left.length != right.length) {
    return false;
  }
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) {
      return false;
    }
  }
  return true;
}

bool _sameRhyme(SpectrumRhymeConstraint? left, SpectrumRhymeConstraint? right) {
  if (left == null || right == null) {
    return left == right;
  }
  return left.type == right.type &&
      left.system == right.system &&
      left.group == right.group &&
      _sameInts(left.positions, right.positions);
}

bool _sameInts(List<int> left, List<int> right) {
  if (left.length != right.length) {
    return false;
  }
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) {
      return false;
    }
  }
  return true;
}

String _delta(int from, int to) {
  final value = to - from;
  return value > 0 ? '+$value' : '$value';
}
