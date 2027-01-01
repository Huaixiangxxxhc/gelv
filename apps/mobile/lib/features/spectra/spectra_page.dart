import 'package:material_ui/material_ui.dart';

import '../../core/adapter_exceptions.dart';
import '../../core/adapters.dart';
import '../../core/feature_matrix.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import 'regulated_verse_patterns.dart';
import 'spectra_models.dart';
import 'spectrum_detail_page.dart';
import 'tone_pattern_text.dart';

enum _SpectraSection {
  catalogs('词谱', 'spectra'),
  regulated('近体格律', 'validation'),
  rhymes('韵表查询', 'rhyme_table'),
  reverse('逆配词谱', 'reverse_match'),
  script('繁简转换', 'script_conversion');

  const _SpectraSection(this.label, this.featureId);

  final String label;
  final String featureId;
}

class SpectraPage extends StatefulWidget {
  const SpectraPage({
    super.key,
    required this.adapter,
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final SpectraAdapter adapter;
  final FeatureMatrix featureMatrix;

  @override
  State<SpectraPage> createState() => _SpectraPageState();
}

class _SpectraPageState extends State<SpectraPage> {
  final TextEditingController _spectrumSearchController =
      TextEditingController();
  final TextEditingController _rhymeCharController = TextEditingController();
  final TextEditingController _reverseController = TextEditingController();
  final TextEditingController _scriptController = TextEditingController();

  late final SpectraAdapter _adapter;
  SpectraDataBundle? _bundle;
  bool _loading = true;
  String? _error;
  _SpectraSection _section = _SpectraSection.catalogs;

  String _catalogGenre = 'ci';
  String _catalogCategory = '全部';
  String _rhymeTone = '全部';
  String? _selectedRhymeGroupName;
  ReverseMatchResultData? _reverseResult;
  bool _reverseNoMatch = false;
  ScriptDirection _scriptDirection = ScriptDirection.simplifiedToTraditional;
  ScriptConversionResult? _scriptResult;
  RegulatedVerseLength _regulatedLength = RegulatedVerseLength.five;
  RegulatedVerseForm _regulatedForm = RegulatedVerseForm.jueju;
  RegulatedVerseStart _regulatedStart = RegulatedVerseStart.pingqi;
  RegulatedVerseFirstLineRhyme _regulatedFirstLineRhyme =
      RegulatedVerseFirstLineRhyme.no;

  @override
  void initState() {
    super.initState();
    _adapter = widget.adapter;
    _loadData();
  }

  @override
  void dispose() {
    _spectrumSearchController.dispose();
    _rhymeCharController.dispose();
    _reverseController.dispose();
    _scriptController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final bundle = await _adapter.loadAll();
      if (!mounted) {
        return;
      }
      setState(() {
        _bundle = bundle;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = error is AdapterException ? error.message : '谱韵数据加载失败，请稍后重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(title: '谱韵'),
              const SizedBox(height: 14),
              _buildSectionTabs(),
              const SizedBox(height: 16),
              if (_loading)
                const AppStatePanel(
                  icon: Icons.hourglass_empty,
                  title: '正在载入谱韵数据',
                  message: '正在读取词谱、韵表、逆配样例与 OpenCC 词典。',
                )
              else if (_error != null)
                AppStatePanel(
                  icon: Icons.error_outline,
                  title: '谱韵数据载入失败',
                  message: _error!,
                  actionLabel: '重试',
                  onAction: _loadData,
                )
              else
                ..._buildSectionContent(_bundle!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTabs() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final section in _SpectraSection.values)
          ChoiceChip(
            key: Key('spectra-section-${section.name}'),
            label: Text(section.label),
            selected: section == _section,
            onSelected: (_) => setState(() => _section = section),
          ),
      ],
    );
  }

  List<Widget> _buildSectionContent(SpectraDataBundle bundle) {
    switch (_section) {
      case _SpectraSection.catalogs:
        return [_buildCatalogs(bundle.spectrum)];
      case _SpectraSection.regulated:
        return [_buildRegulatedVerse()];
      case _SpectraSection.rhymes:
        return [_buildRhymes(bundle.rhyme)];
      case _SpectraSection.reverse:
        return [_buildReverse(bundle)];
      case _SpectraSection.script:
        return [_buildScript(bundle.scriptMapping)];
    }
  }

  Widget _buildCatalogs(SpectrumDataset dataset) {
    // 分类来自数据本身（真实词谱为“词牌”，夹具为小令/中令/长调），避免写死分类导致真实数据被过滤为空。
    final categories = <String>['全部'];
    for (final tune in dataset.tunes) {
      if (!categories.contains(tune.category)) {
        categories.add(tune.category);
      }
    }
    final activeCategory = categories.contains(_catalogCategory)
        ? _catalogCategory
        : '全部';
    if (activeCategory != _catalogCategory && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _catalogCategory != activeCategory) {
          setState(() => _catalogCategory = activeCategory);
        }
      });
    }
    final filtered = dataset.tunes
        .where((tune) {
          final categoryMatches =
              activeCategory == '全部' || tune.category == activeCategory;
          return categoryMatches &&
              tune.matchesQuery(_spectrumSearchController.text);
        })
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('catalog-genre-ci'),
              label: const Text('词谱'),
              selected: _catalogGenre == 'ci',
              onSelected: (_) => setState(() => _catalogGenre = 'ci'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ...[
          TextField(
            key: const Key('spectrum-search-field'),
            controller: _spectrumSearchController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '按词牌或别名搜索',
              hintText: '例如：忆江南、望江南、江南好',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in categories)
                ChoiceChip(
                  key: Key('spectrum-category-$category'),
                  label: Text(category),
                  selected: activeCategory == category,
                  onSelected: (_) {
                    setState(() => _catalogCategory = category);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            const AppStatePanel(
              icon: Icons.search_off,
              title: '没有匹配的词牌',
              message: '当前搜索与分类条件下没有词牌，请清除筛选或切换分类。',
            )
          else
            for (var index = 0; index < filtered.length; index++) ...[
              _TuneListItem(
                tune: filtered[index],
                onOpen: () => _openTune(dataset.book, filtered[index]),
              ),
              if (index != filtered.length - 1) const SizedBox(height: 10),
            ],
        ],
      ],
    );
  }

  void _openTune(SpectrumBook book, SpectrumTune tune) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpectrumDetailPage(book: book, tune: tune),
      ),
    );
  }

  Widget _buildRegulatedVerse() {
    final theme = Theme.of(context);
    final pattern = regulatedVersePattern(
      length: _regulatedLength,
      form: _regulatedForm,
      start: _regulatedStart,
      firstLineRhyme: _regulatedFirstLineRhyme,
    );
    return Column(
      key: const Key('regulated-verse-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _regulatedChoiceRow<RegulatedVerseLength>(
          title: '字数',
          options: RegulatedVerseLength.values,
          selected: _regulatedLength,
          labelOf: (value) => value.label,
          keyOf: (value) => 'regulated-length-${value.name}',
          onSelected: (value) => setState(() => _regulatedLength = value),
        ),
        const SizedBox(height: 10),
        _regulatedChoiceRow<RegulatedVerseForm>(
          title: '体裁',
          options: RegulatedVerseForm.values,
          selected: _regulatedForm,
          labelOf: (value) => value.label,
          keyOf: (value) => 'regulated-form-${value.name}',
          onSelected: (value) => setState(() => _regulatedForm = value),
        ),
        const SizedBox(height: 10),
        _regulatedChoiceRow<RegulatedVerseStart>(
          title: '起式',
          options: RegulatedVerseStart.values,
          selected: _regulatedStart,
          labelOf: (value) => value.label,
          keyOf: (value) => 'regulated-start-${value.name}',
          onSelected: (value) => setState(() => _regulatedStart = value),
        ),
        const SizedBox(height: 10),
        _regulatedChoiceRow<RegulatedVerseFirstLineRhyme>(
          title: '首句',
          options: RegulatedVerseFirstLineRhyme.values,
          selected: _regulatedFirstLineRhyme,
          labelOf: (value) => value.label,
          keyOf: (value) => 'regulated-rhyme-${value.name}',
          onSelected: (value) =>
              setState(() => _regulatedFirstLineRhyme = value),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppPalette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                pattern.title,
                key: const Key('regulated-pattern-title'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _RegulatedMeta(
                    label: '${pattern.lineCount} 句',
                    value: '${pattern.charCount} 字',
                  ),
                  _RegulatedMeta(label: '押韵', value: pattern.rhymeRule),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 14,
                runSpacing: 8,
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
              const SizedBox(height: 14),
              for (var index = 0; index < pattern.lines.length; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          '第 ${index + 1} 句',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: AppPalette.mutedInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TonePatternText(
                          key: Key('regulated-pattern-line-${index + 1}'),
                          pattern: pattern.lines[index],
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 10),
              Text(
                pattern.structureNote,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 6),
              Text(
                '格律要点：平仄相间、粘对合律；偶句押平声韵；避免孤平、三平尾、三仄尾。'
                '表中为通行正格，部分一三/一三五字可平可仄。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppPalette.mutedInk,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _regulatedChoiceRow<T>({
    required String title,
    required List<T> options,
    required T selected,
    required String Function(T value) labelOf,
    required String Function(T value) keyOf,
    required ValueChanged<T> onSelected,
  }) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 46,
          child: Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: AppPalette.mutedInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final option in options)
          ChoiceChip(
            key: Key(keyOf(option)),
            label: Text(labelOf(option)),
            selected: option == selected,
            onSelected: (_) => onSelected(option),
          ),
      ],
    );
  }

  Widget _buildRhymes(RhymeDataset dataset) {
    final toneGroups = dataset.groups
        .where((group) => _rhymeTone == '全部' || group.tone == _rhymeTone)
        .toList(growable: false);
    final query = _rhymeCharController.text.trim();
    final visibleGroups = query.isEmpty
        ? toneGroups
        : toneGroups
              .where((group) => group.containsCharacter(query))
              .toList(growable: false);
    RhymeGroupInfo? selectedGroup;
    for (final group in dataset.groups) {
      if (group.name == _selectedRhymeGroupName) {
        selectedGroup = group;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('rhyme-char-search'),
          controller: _rhymeCharController,
          onChanged: (_) => setState(() => _selectedRhymeGroupName = null),
          decoration: const InputDecoration(
            labelText: '按字查韵',
            hintText: '输入一个汉字，例如：看',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tone in const ['全部', '平', '仄', '入'])
              ChoiceChip(
                key: Key('rhyme-tone-$tone'),
                label: Text(tone),
                selected: _rhymeTone == tone,
                onSelected: (_) => setState(() {
                  _rhymeTone = tone;
                  _selectedRhymeGroupName = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (visibleGroups.isEmpty)
          AppStatePanel(
            icon: Icons.search_off,
            title: query.isEmpty ? '当前筛选下没有韵部' : '未找到该字的韵部',
            message: query.isEmpty
                ? '请切换平、仄、入或全部筛选。'
                : '“$query”在当前本地韵表与声调筛选下没有匹配记录。',
          )
        else ...[
          if (query.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '“$query”的韵部查询结果：${visibleGroups.length} 个',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          for (var index = 0; index < visibleGroups.length; index++) ...[
            _RhymeGroupTile(
              group: visibleGroups[index],
              selected: visibleGroups[index].name == _selectedRhymeGroupName,
              onTap: () {
                setState(() {
                  _selectedRhymeGroupName = visibleGroups[index].name;
                });
              },
            ),
            if (index != visibleGroups.length - 1) const SizedBox(height: 8),
          ],
          if (selectedGroup != null) ...[
            const SizedBox(height: 14),
            _RhymeGroupDetail(group: selectedGroup, dataset: dataset),
          ],
        ],
      ],
    );
  }

  Widget _buildReverse(SpectraDataBundle bundle) {
    final result = _reverseResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final sample in bundle.reverseSamples.samples)
              ChoiceChip(
                key: Key('reverse-sample-${sample.id}'),
                label: Text(sample.label),
                selected: _reverseResult == sample.result,
                onSelected: (_) => _loadReverseSample(sample),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('reverse-input-field'),
          controller: _reverseController,
          minLines: 2,
          maxLines: 5,
          onChanged: (_) => setState(() {
            _reverseResult = null;
            _reverseNoMatch = false;
          }),
          decoration: const InputDecoration(
            labelText: '输入整首词或残句',
            hintText: '例如：江南好，风景旧曾谙……',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('reverse-run-button'),
            onPressed: () => _runReverseMatch(bundle),
            icon: const Icon(Icons.play_arrow_outlined),
            label: const Text('开始逆配'),
          ),
        ),
        const SizedBox(height: 14),
        if (_reverseNoMatch)
          const AppStatePanel(
            icon: Icons.search_off,
            title: '未找到对应示例',
            message: '当前输入未匹配到本地逆配样例，请选择“完整词”或“残句”示例。',
          )
        else if (result == null)
          const AppStatePanel(
            icon: Icons.route_outlined,
            title: '尚未逆配',
            message: '输入诗词或选择示例后，按得分降序查看候选、平仄命中率和残句说明。',
          )
        else
          _buildReverseResults(result),
      ],
    );
  }

  void _loadReverseSample(ReverseMatchSample sample) {
    _reverseController.text = sample.inputText;
    setState(() {
      _reverseResult = sample.result;
      _reverseNoMatch = false;
    });
  }

  void _runReverseMatch(SpectraDataBundle bundle) {
    final input = _reverseController.text.trim();
    if (input.isEmpty) {
      setState(() {
        _reverseResult = null;
        _reverseNoMatch = false;
      });
      return;
    }
    final sample = bundle.findReverseSample(input);
    setState(() {
      _reverseResult = sample?.result;
      _reverseNoMatch = sample == null;
    });
  }

  Widget _buildReverseResults(ReverseMatchResultData result) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: '逆配候选',
          subtitle:
              '输入 ${result.inputLines.length} 句 · 已按 score 降序 · 数据集 ${result.datasetVersion.id} @ ${result.datasetVersion.version}',
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < result.candidates.length; index++) ...[
          _ReverseCandidateCard(candidate: result.candidates[index]),
          if (index != result.candidates.length - 1) const SizedBox(height: 12),
        ],
        const SizedBox(height: 10),
        Text(
          '说明：残句只对已有句位计分，缺失句位明确不计为满足。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppPalette.mutedInk,
          ),
        ),
      ],
    );
  }

  Widget _buildScript(ScriptMappingDataset dataset) {
    final result = _scriptResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final direction in ScriptDirection.values)
              ChoiceChip(
                key: Key(
                  'script-direction-${direction == ScriptDirection.simplifiedToTraditional ? 's2t' : 't2s'}',
                ),
                label: Text(direction.label),
                selected: direction == _scriptDirection,
                onSelected: (_) => setState(() {
                  _scriptDirection = direction;
                  _scriptResult = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('script-input-field'),
          controller: _scriptController,
          minLines: 2,
          maxLines: 5,
          onChanged: (_) => setState(() => _scriptResult = null),
          decoration: const InputDecoration(
            labelText: '输入待转换文本',
            hintText: '例如：国风诗词语韵声调',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              key: const Key('script-convert-button'),
              onPressed: () => _runScriptConversion(dataset),
              icon: const Icon(Icons.translate_outlined),
              label: const Text('转换'),
            ),
            OutlinedButton.icon(
              key: const Key('script-example-button'),
              onPressed: () {
                _scriptController.text = '国风诗词语韵声调乐怀忆归来旧乡万门泪台却峰恒';
                setState(() => _scriptResult = null);
              },
              icon: const Icon(Icons.auto_fix_high_outlined),
              label: const Text('填入示例'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (result == null)
          const AppStatePanel(
            icon: Icons.translate_outlined,
            title: '尚未转换',
            message: '输入文本或点击“填入示例”，选择方向后查看逐字差异与映射来源。',
          )
        else
          _ScriptResultView(result: result),
      ],
    );
  }

  void _runScriptConversion(ScriptMappingDataset dataset) {
    final input = _scriptController.text;
    if (input.trim().isEmpty) {
      setState(() => _scriptResult = null);
      return;
    }
    setState(() {
      _scriptResult = dataset.convert(input, _scriptDirection);
    });
  }
}

class _RegulatedMeta extends StatelessWidget {
  const _RegulatedMeta({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text('$label：$value', style: theme.textTheme.labelMedium),
    );
  }
}

class _TuneListItem extends StatelessWidget {
  const _TuneListItem({required this.tune, required this.onOpen});

  final SpectrumTune tune;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppPalette.border),
      ),
      child: ListTile(
        key: Key('spectrum-tune-${tune.id}'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: Icon(
          Icons.library_music_outlined,
          color: theme.colorScheme.primary,
        ),
        title: Text(
          tune.name,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '别名：${tune.aliases.join('、')} · ${tune.category} · '
            '${tune.variants.length} 个格体',
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onOpen,
      ),
    );
  }
}

class _RhymeGroupTile extends StatelessWidget {
  const _RhymeGroupTile({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final RhymeGroupInfo group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? AppPalette.primarySoft : AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        side: BorderSide(
          color: selected ? AppPalette.primary : AppPalette.border,
        ),
      ),
      child: ListTile(
        key: Key('rhyme-result-${group.order}'),
        title: Text(
          group.name,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text('声调：${group.tone} · 收字 ${group.characterList.length} 个'),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _RhymeGroupDetail extends StatelessWidget {
  const _RhymeGroupDetail({required this.group, required this.dataset});

  final RhymeGroupInfo group;
  final RhymeDataset dataset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('rhyme-group-detail'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${group.name} · ${group.tone}声',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '来源：${dataset.system.name} · ${dataset.system.version} · 收字 ${group.characterList.length} 个',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final char in group.characterList)
                Semantics(
                  label: '${group.name}收字 $char',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppPalette.paper,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppPalette.border),
                    ),
                    child: Text(
                      char,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReverseCandidateCard extends StatelessWidget {
  const _ReverseCandidateCard({required this.candidate});

  final ReverseMatchCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scorePercent = (candidate.score * 100).toStringAsFixed(1);
    final tonePercent = (candidate.toneMatchRate * 100).toStringAsFixed(0);
    return Semantics(
      label:
          '${candidate.tuneName}${candidate.variantName}，得分 $scorePercent%，'
          '命中句 ${candidate.matchedLines}/${candidate.totalInputLines}，'
          '平仄命中率 $tonePercent%，韵位一致性 ${candidate.rhymeConsistencyLabel}',
      child: Container(
        key: Key('reverse-candidate-${candidate.variantId}'),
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
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${candidate.tuneName} · ${candidate.variantName}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '得分 $scorePercent%',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppPalette.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: candidate.score,
              minHeight: 8,
              semanticsLabel: '${candidate.variantName}候选得分 $scorePercent%',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                Text(
                  '命中句数：${candidate.matchedLines}/${candidate.totalInputLines}',
                ),
                Text(
                  '平仄命中率：${candidate.toneMatches}/${candidate.toneTotal}（$tonePercent%）',
                ),
                Text('韵位一致性：${candidate.rhymeConsistencyLabel}'),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '格体 ID：${candidate.variantId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppPalette.mutedInk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              candidate.conflicts.isEmpty
                  ? '冲突条件：无'
                  : '冲突条件：${candidate.conflicts.join('；')}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: candidate.conflicts.isEmpty
                    ? AppPalette.mutedInk
                    : AppPalette.error,
              ),
            ),
            if (candidate.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final note in candidate.notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '说明：$note',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppPalette.info,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScriptResultView extends StatelessWidget {
  const _ScriptResultView({required this.result});

  final ScriptConversionResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final differences = result.differences;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: '转换结果',
          subtitle:
              '${result.direction.label} · 原文 ${result.input.runes.length} 字 / ${result.chars.length} 段 · 差异 ${differences.length} 处',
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('原文：${result.input}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              Text(
                '结果：${result.output}',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var index = 0; index < result.chars.length; index++)
                    _ScriptCharTile(
                      conversion: result.chars[index],
                      index: index,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SectionHeading(
          title: '映射来源与说明',
          subtitle: differences.isEmpty
              ? '未命中 OpenCC 词典映射，字符保持不变。'
              : '逐项展示原文片段、转换结果、映射类型、说明与来源。',
        ),
        const SizedBox(height: 8),
        if (differences.isEmpty)
          const AppStatePanel(
            icon: Icons.info_outline,
            title: '没有字符发生变化',
            message: '当前输入未命中 OpenCC 简繁词典，字符保持不变。',
          )
        else
          for (var index = 0; index < differences.length; index++) ...[
            _ScriptDifferenceRow(
              conversion: differences[index],
              dataset: result.dataset,
            ),
            if (index != differences.length - 1) const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _ScriptCharTile extends StatelessWidget {
  const _ScriptCharTile({required this.conversion, required this.index});

  final ScriptCharConversion conversion;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = conversion.changed
        ? '${conversion.original} → ${conversion.converted}'
        : '${conversion.original} 保持';
    return Semantics(
      label: '原文第 ${conversion.index + 1} 字：$label',
      child: Container(
        key: Key('script-char-$index'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: conversion.changed ? AppPalette.primarySoft : AppPalette.paper,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: conversion.changed ? AppPalette.primary : AppPalette.border,
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: conversion.changed
                ? AppPalette.primary
                : AppPalette.mutedInk,
            fontWeight: conversion.changed ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ScriptDifferenceRow extends StatelessWidget {
  const _ScriptDifferenceRow({required this.conversion, required this.dataset});

  final ScriptCharConversion conversion;
  final ScriptMappingDataset dataset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rule = conversion.rule!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${conversion.original} → ${conversion.converted}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text('类型：${rule.kind}'),
          Text('说明：${rule.note}'),
          Text(
            '来源：${dataset.source.sourceId} @ ${dataset.source.version}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}
