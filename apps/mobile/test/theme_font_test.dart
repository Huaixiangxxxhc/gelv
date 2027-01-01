import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('theme applies a unified CJK font stack', () {
    final theme = AppTheme.light();
    final body = theme.textTheme.bodyMedium;
    expect(body, isNotNull);
    expect(body!.fontFamily, isNotNull);
    expect(body.fontFamilyFallback, contains('Microsoft YaHei UI'));
    expect(body.fontFamilyFallback, contains('Noto Sans CJK SC'));
  });

  testWidgets('default text style inherits unified font stack', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Text('格律校验')),
      ),
    );
    final style = tester.widget<Text>(find.text('格律校验')).style;
    final effective = DefaultTextStyle.of(tester.element(find.text('格律校验')))
        .style;
    final fallback = style?.fontFamilyFallback ?? effective.fontFamilyFallback;
    expect(fallback, contains('Microsoft YaHei UI'));
  });
}
