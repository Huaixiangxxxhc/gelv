import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'app_page.dart';
import 'state_views.dart';

class FeatureEntry {
  const FeatureEntry({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;
}

class FeatureHubPage extends StatelessWidget {
  const FeatureHubPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.entries,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final String title;
  final String subtitle;
  final List<FeatureEntry> entries;
  final String emptyTitle;
  final String emptyMessage;

  void _openEntry(BuildContext context, FeatureEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaceholderFeaturePage(
          title: entry.title,
          description: entry.description,
        ),
      ),
    );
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageHeading(title: title, subtitle: subtitle),
              const SizedBox(height: 18),
              if (entries.isEmpty)
                AppStatePanel(
                  icon: Icons.inbox_outlined,
                  title: emptyTitle,
                  message: emptyMessage,
                )
              else
                _FeatureEntryList(
                  entries: entries,
                  onOpen: (entry) => _openEntry(context, entry),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureEntryList extends StatelessWidget {
  const _FeatureEntryList({required this.entries, required this.onOpen});

  final List<FeatureEntry> entries;
  final ValueChanged<FeatureEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (var index = 0; index < entries.length; index++) ...[
          Material(
            color: AppPalette.surface,
            clipBehavior: Clip.antiAlias,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              side: BorderSide(color: AppPalette.border),
            ),
            child: ListTile(
              key: Key('feature-entry-${entries[index].id}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 10,
              ),
              leading: Icon(
                entries[index].icon,
                color: theme.colorScheme.primary,
              ),
              title: Text(
                entries[index].title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  entries[index].description,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onOpen(entries[index]),
            ),
          ),
          if (index != entries.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class PlaceholderFeaturePage extends StatelessWidget {
  const PlaceholderFeaturePage({
    super.key,
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppStatePanel(
                    icon: Icons.construction_outlined,
                    title: '尚未接入数据',
                    message: description,
                    actionLabel: '返回',
                    onAction: () => Navigator.of(context).pop(),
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
