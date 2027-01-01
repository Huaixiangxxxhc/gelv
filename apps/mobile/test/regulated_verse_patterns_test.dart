import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/spectra/regulated_verse_patterns.dart';

void main() {
  test('covers all 16 combinations of length/form/start/first-line rhyme', () {
    var count = 0;
    for (final length in RegulatedVerseLength.values) {
      for (final form in RegulatedVerseForm.values) {
        for (final start in RegulatedVerseStart.values) {
          for (final rhyme in RegulatedVerseFirstLineRhyme.values) {
            final pattern = regulatedVersePattern(
              length: length,
              form: form,
              start: start,
              firstLineRhyme: rhyme,
            );
            count++;
            expect(pattern.lineCount, form.lineCount);
            expect(pattern.charCount, length.charsPerLine * form.lineCount);
            expect(pattern.lines, hasLength(form.lineCount));
            for (final line in pattern.lines) {
              expect(line.length, length.charsPerLine);
              expect(RegExp(r'^[平仄中]+$').hasMatch(line), isTrue);
            }
            expect(pattern.title, contains(length.label));
            expect(pattern.title, contains(form.label));
            expect(pattern.title, contains(start.label));
            expect(pattern.title, contains(rhyme.label));
          }
        }
      }
    }
    expect(count, 16);
  });

  test('canonical five/seven and jueju/lvshi patterns are correct', () {
    final fivePingNo = regulatedVersePattern(
      length: RegulatedVerseLength.five,
      form: RegulatedVerseForm.jueju,
      start: RegulatedVerseStart.pingqi,
      firstLineRhyme: RegulatedVerseFirstLineRhyme.no,
    );
    expect(fivePingNo.lines, ['平平平仄仄', '仄仄仄平平', '仄仄平平仄', '平平仄仄平']);

    final sevenZeYesLvshi = regulatedVersePattern(
      length: RegulatedVerseLength.seven,
      form: RegulatedVerseForm.lvshi,
      start: RegulatedVerseStart.zeqi,
      firstLineRhyme: RegulatedVerseFirstLineRhyme.yes,
    );
    expect(sevenZeYesLvshi.lines.first, '仄仄平平仄仄平');
    expect(sevenZeYesLvshi.lines[4], '仄仄平平平仄仄');
    expect(sevenZeYesLvshi.lines.last, '仄仄平平仄仄平');
  });
}
