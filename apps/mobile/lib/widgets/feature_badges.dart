import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class ExperimentalBadge extends StatelessWidget {
  const ExperimentalBadge({super.key, this.label = '实验'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '实验功能',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppPalette.infoSoft,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppPalette.info),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: AppPalette.info, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
