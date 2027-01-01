import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/spectra/tone_pattern_text.dart';
import 'package:gelv_mobile/theme/app_theme.dart';

void main() {
  testWidgets('renders 平 black, 中 green, 仄 red', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TonePatternText(pattern: '平中仄')),
      ),
    );

    final richText = tester.widget<RichText>(
      find.descendant(
        of: find.byType(TonePatternText),
        matching: find.byType(RichText),
      ),
    );
    final span = richText.text as TextSpan;
    final colors = <String, Color?>{};
    void collect(InlineSpan node) {
      if (node is! TextSpan) {
        return;
      }
      if (node.text != null && node.text!.isNotEmpty) {
        colors[node.text!] = node.style?.color;
      }
      for (final child in node.children ?? const <InlineSpan>[]) {
        collect(child);
      }
    }

    collect(span);
    expect(span.toPlainText(), '平中仄');
    expect(colors['平'], Colors.black);
    expect(colors['中'], AppPalette.success);
    expect(colors['仄'], AppPalette.error);

    final semantics = tester.getSemantics(find.byType(TonePatternText));
    expect(semantics.label, contains('平为黑色'));
    expect(semantics.label, contains('中为绿色'));
    expect(semantics.label, contains('仄为红色'));
  });
}
