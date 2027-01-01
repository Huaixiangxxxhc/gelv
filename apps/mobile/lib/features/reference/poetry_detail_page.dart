import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../widgets/app_page.dart';
import 'reference_models.dart';

class PoetryDetailPage extends StatelessWidget {
  const PoetryDetailPage({super.key, required this.work});

  final PoetryWorkGroup work;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(work.title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeading(
                    title: work.title,
                    subtitle:
                        '${work.author} · ${work.dynasty} · ${work.genre}',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Meta(label: 'work_id', value: work.workId),
                      _Meta(label: '来源版本', value: '${work.versions.length} 个'),
                      _Meta(label: '体裁', value: work.genre),
                    ],
                  ),
                  const SizedBox(height: 14),
                  InlineNotice(
                    icon: Icons.library_books_outlined,
                    message: '同一 work_id 的跨来源记录合并展示；以下并列保留各来源原文、版本、许可与审核状态。',
                  ),
                  const SizedBox(height: 14),
                  for (
                    var index = 0;
                    index < work.versions.length;
                    index++
                  ) ...[
                    _SourceVersionSection(record: work.versions[index]),
                    if (index != work.versions.length - 1)
                      const SizedBox(height: 14),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    '原文按来源版本原样展示，页面不合并或改写不同来源之间的换行与标点差异。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppPalette.mutedInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceVersionSection extends StatelessWidget {
  const _SourceVersionSection({required this.record});

  final PoetryRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: Key('poetry-version-${record.sourceId}'),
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
                record.sourceId,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              _Meta(label: '版本', value: record.version),
              _Meta(label: '许可', value: record.license),
              _Meta(label: '审核', value: record.reviewStatus),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '来源记录：${record.sourceRecordId} · 许可链接：${record.licenseUrl}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppPalette.mutedInk,
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(
            record.text,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.label, required this.value});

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
