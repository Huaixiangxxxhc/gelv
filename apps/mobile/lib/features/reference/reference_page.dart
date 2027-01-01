import 'package:material_ui/material_ui.dart';

import '../../core/adapter_exceptions.dart';
import '../../core/adapters.dart';
import '../../core/feature_matrix.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import '../../widgets/state_views.dart';
import 'poetry_detail_page.dart';
import 'reference_models.dart';

enum _ReferenceSection {
  poetry('诗词作品库'),
  allusion('典故');

  const _ReferenceSection(this.label);

  final String label;
}

class ReferencePage extends StatefulWidget {
  const ReferencePage({
    super.key,
    required this.adapter,
    this.featureMatrix = FeatureMatrix.fallback,
  });

  final ReferenceAdapter adapter;
  final FeatureMatrix featureMatrix;

  @override
  State<ReferencePage> createState() => _ReferencePageState();
}

class _ReferencePageState extends State<ReferencePage> {
  final TextEditingController _poetrySearchController = TextEditingController();
  final TextEditingController _allusionSearchController =
      TextEditingController();
  final GlobalKey _allusionDetailKey = GlobalKey();

  late final ReferenceAdapter _adapter;
  ReferenceIndexData? _data;
  List<String> _allusionSearchTexts = const [];
  bool _loading = true;
  String? _error;
  _ReferenceSection _section = _ReferenceSection.poetry;
  String? _selectedAllusionId;

  @override
  void initState() {
    super.initState();
    _adapter = widget.adapter;
    _loadAll();
  }

  @override
  void dispose() {
    _poetrySearchController.dispose();
    _allusionSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await _adapter.loadAll();
      if (!mounted) {
        return;
      }
      setState(() {
        _data = data;
        _allusionSearchTexts = [
          for (final record in data.allusionRecords)
            _allusionSearchText(record).toLowerCase(),
        ];
        _selectedAllusionId = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = error is AdapterException ? error.message : '资料库加载失败，请稍后重试。';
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
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(title: '资料'),
              const SizedBox(height: 14),
              _buildSectionTabs(),
              const SizedBox(height: 16),
              if (_loading)
                const AppStatePanel(
                  icon: Icons.hourglass_empty,
                  title: '正在载入资料库',
                  message: '正在读取诗词作品、典故与来源信息。',
                )
              else if (_error != null)
                AppStatePanel(
                  icon: Icons.error_outline,
                  title: '资料库载入失败',
                  message: _error!,
                  actionLabel: '重试',
                  onAction: _loadAll,
                )
              else
                ..._buildContent(_data!),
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
        for (final section in _ReferenceSection.values)
          ChoiceChip(
            key: Key('reference-section-${section.name}'),
            label: Text(section.label),
            selected: section == _section,
            onSelected: (_) => setState(() => _section = section),
          ),
      ],
    );
  }

  List<Widget> _buildContent(ReferenceIndexData data) {
    switch (_section) {
      case _ReferenceSection.poetry:
        return [_buildPoetry(data)];
      case _ReferenceSection.allusion:
        return [_buildAllusions(data)];
    }
  }

  Widget _buildPoetry(ReferenceIndexData data) {
    final works = data.poetryWorks
        .where((work) => work.matches(_poetrySearchController.text, '全部'))
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('poetry-search-field'),
          controller: _poetrySearchController,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '按字、词、来源、作者或篇名搜索',
            hintText: '例如：山、王维、静夜思',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('poetry-source-全部'),
              label: const Text('全部'),
              selected: true,
              onSelected: (_) {},
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (works.isEmpty)
          const AppStatePanel(
            icon: Icons.search_off,
            title: '没有匹配的诗词作品',
            message: '请清除或调整搜索词，系统不会补写不存在的作品。',
          )
        else
          for (var index = 0; index < works.length; index++) ...[
            _PoetryWorkTile(
              work: works[index],
              onTap: () => _openPoetry(works[index]),
            ),
            if (index != works.length - 1) const SizedBox(height: 10),
          ],
      ],
    );
  }

  void _openPoetry(PoetryWorkGroup work) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PoetryDetailPage(work: work)),
    );
  }

  Widget _buildAllusions(ReferenceIndexData data) {
    final query = _allusionSearchController.text.trim().toLowerCase();
    final allusions = query.isEmpty
        ? data.allusionRecords
        : [
            for (var index = 0; index < data.allusionRecords.length; index++)
              if (_allusionSearchTexts[index].contains(query))
                data.allusionRecords[index],
          ];
    final listHeight = MediaQuery.sizeOf(context).height >= 900 ? 560.0 : 360.0;
    final resultList = SizedBox(
      height: listHeight,
      child: ListView.separated(
        key: const Key('allusion-results-list'),
        primary: false,
        itemCount: allusions.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final allusion = allusions[index];
          return _AllusionTile(
            allusion: allusion,
            selected: allusion.id == _selectedAllusionId,
            onTap: () => _selectAllusion(allusion.id),
          );
        },
      ),
    );
    final detail = KeyedSubtree(
      key: _allusionDetailKey,
      child: _buildAllusionDetail(data),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('reference-search-field'),
          controller: _allusionSearchController,
          onChanged: (_) => setState(() => _selectedAllusionId = null),
          decoration: const InputDecoration(
            labelText: '搜索典故、典源、人物或地点',
            hintText: '例如：破釜沉舟、焚书坑儒、项羽',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 14),
        if (allusions.isEmpty)
          const AppStatePanel(
            icon: Icons.search_off,
            title: '没有找到匹配典故',
            message: '无来源内容不展示为事实，系统不会自动补写典故。',
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 860) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 380, child: resultList),
                    const SizedBox(width: 14),
                    Expanded(child: detail),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [resultList, const SizedBox(height: 14), detail],
              );
            },
          ),
      ],
    );
  }

  void _selectAllusion(String id) {
    setState(() => _selectedAllusionId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final detailContext = _allusionDetailKey.currentContext;
      if (!mounted || detailContext == null) {
        return;
      }
      Scrollable.ensureVisible(detailContext, alignment: 0.08);
    });
  }

  Widget _buildAllusionDetail(ReferenceIndexData data) {
    final allusionId = _selectedAllusionId;
    if (allusionId != null) {
      for (final allusion in data.allusionRecords) {
        if (allusion.id == allusionId) {
          return _AllusionDetail(allusion: allusion);
        }
      }
    }
    return const AppStatePanel(
      icon: Icons.touch_app_outlined,
      title: '选择典故查看详情',
      message: '点击左侧/上方典故，查看典源、释义、书证与来源卡片。',
    );
  }
}

String _allusionSearchText(AllusionRecord record) {
  return [
    record.headword,
    record.aliases.join(' '),
    record.title,
    record.author ?? '',
    record.work ?? '',
    record.dynasty ?? '',
    record.allusionFact,
    record.definition,
    record.text,
    record.persons.join(' '),
    record.places.join(' '),
  ].join(' ');
}

class _PoetryWorkTile extends StatelessWidget {
  const _PoetryWorkTile({required this.work, required this.onTap});

  final PoetryWorkGroup work;
  final VoidCallback onTap;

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
        key: Key('poetry-work-${work.workId}'),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: Icon(
          Icons.menu_book_outlined,
          color: theme.colorScheme.primary,
        ),
        title: Text(
          '${work.title} · ${work.author}',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${work.dynasty} · ${work.genre} · ${work.versions.length} 个来源版本',
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _AllusionTile extends StatelessWidget {
  const _AllusionTile({
    required this.allusion,
    required this.selected,
    required this.onTap,
  });

  final AllusionRecord allusion;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
        key: Key('allusion-${allusion.id}'),
        title: Text(
          allusion.headword,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${allusion.dynasty ?? '时代未详'} · ${allusion.definition}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _AllusionDetail extends StatelessWidget {
  const _AllusionDetail({required this.allusion});

  final AllusionRecord allusion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('allusion-detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          title: '典故：${allusion.headword}',
          subtitle:
              '${allusion.dynasty ?? '时代未详'} · 别名：${allusion.aliases.isEmpty ? '无' : allusion.aliases.join('、')}',
        ),
        const SizedBox(height: 10),
        _DetailBlock(
          title: '典源与释义',
          children: [
            Text('典源：${allusion.allusionFact}'),
            const SizedBox(height: 6),
            Text('释义：${allusion.definition}'),
            const SizedBox(height: 6),
            Text(
              '人物：${allusion.persons.isEmpty ? '未提供' : allusion.persons.join('、')} · '
              '地点：${allusion.places.isEmpty ? '未提供' : allusion.places.join('、')}',
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '书证与来源',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final citation in allusion.citations) ...[
          _CitationCard(citation: citation),
          const SizedBox(height: 8),
        ],
        _SourceSummary(
          sourceId: allusion.sourceId,
          version: allusion.version,
          license: allusion.license,
          licenseUrl: allusion.licenseUrl,
          reviewStatus: allusion.reviewStatus,
          evidenceIds: allusion.evidenceIds,
        ),
      ],
    );
  }
}

class _DetailBlock extends StatelessWidget {
  const _DetailBlock({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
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
            title,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _CitationCard extends StatelessWidget {
  const _CitationCard({required this.citation});

  final ReferenceCitation citation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.infoSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.info),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '来源引用',
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppPalette.info,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            citation.quote,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
          ),
          const SizedBox(height: 8),
          Text(
            '${citation.work}${citation.chapter == null ? '' : '·${citation.chapter}'}'
            '${citation.author == null ? '' : ' · ${citation.author}'}'
            '${citation.dynasty == null ? '' : ' · ${citation.dynasty}'}',
            style: theme.textTheme.bodySmall,
          ),
          Text(
            '来源：${citation.sourceId} @ ${citation.version} · 许可 ${citation.license} · 证据 ${citation.evidenceId}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceSummary extends StatelessWidget {
  const _SourceSummary({
    required this.sourceId,
    required this.version,
    required this.license,
    required this.licenseUrl,
    required this.reviewStatus,
    required this.evidenceIds,
  });

  final String sourceId;
  final String version;
  final String license;
  final String licenseUrl;
  final String reviewStatus;
  final List<String> evidenceIds;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      child: Text(
        '来源：$sourceId @ $version · 许可 $license（$licenseUrl） · '
        '审核 $reviewStatus · 证据 ID：${evidenceIds.join('、')}',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: AppPalette.mutedInk),
      ),
    );
  }
}
