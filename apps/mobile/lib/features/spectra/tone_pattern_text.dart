import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// 词谱/近体格律平仄文字：平黑色、中绿色、仄红色。
class TonePatternText extends StatelessWidget {
  const TonePatternText({super.key, required this.pattern, this.style});

  final String pattern;
  final TextStyle? style;

  static Color colorFor(String value) {
    return switch (value) {
      '平' => Colors.black,
      '中' => AppPalette.success,
      '仄' => AppPalette.error,
      _ => AppPalette.ink,
    };
  }

  @override
  Widget build(BuildContext context) {
    final base =
        style ?? Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    return Semantics(
      label: '平仄格式：$pattern。平为黑色，中为绿色，仄为红色。',
      child: Text.rich(
        TextSpan(
          style: base.copyWith(fontWeight: base.fontWeight ?? FontWeight.w700),
          children: [
            for (final rune in pattern.runes)
              TextSpan(
                text: String.fromCharCode(rune),
                style: TextStyle(color: colorFor(String.fromCharCode(rune))),
              ),
          ],
        ),
      ),
    );
  }
}
