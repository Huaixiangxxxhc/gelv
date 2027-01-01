enum RegulatedVerseLength {
  five('五言', 5),
  seven('七言', 7);

  const RegulatedVerseLength(this.label, this.charsPerLine);

  final String label;
  final int charsPerLine;
}

enum RegulatedVerseForm {
  jueju('绝句', 4),
  lvshi('律诗', 8);

  const RegulatedVerseForm(this.label, this.lineCount);

  final String label;
  final int lineCount;
}

enum RegulatedVerseStart {
  pingqi('平起'),
  zeqi('仄起');

  const RegulatedVerseStart(this.label);

  final String label;
}

enum RegulatedVerseFirstLineRhyme {
  no('首句不入韵'),
  yes('首句入韵');

  const RegulatedVerseFirstLineRhyme(this.label);

  final String label;
}

class RegulatedVersePattern {
  const RegulatedVersePattern({
    required this.length,
    required this.form,
    required this.start,
    required this.firstLineRhyme,
    required this.lines,
  });

  final RegulatedVerseLength length;
  final RegulatedVerseForm form;
  final RegulatedVerseStart start;
  final RegulatedVerseFirstLineRhyme firstLineRhyme;
  final List<String> lines;

  String get title =>
      '${length.label}${form.label} · ${start.label} · ${firstLineRhyme.label}';

  int get lineCount => lines.length;

  int get charCount => length.charsPerLine * lines.length;

  String get rhymeRule => '偶数句押平声韵；${firstLineRhyme.label}。';

  String get structureNote => form == RegulatedVerseForm.lvshi
      ? '共 8 句、$charCount 字；中间两联（第 3–4 句、第 5–6 句）按律诗惯例宜对仗。'
      : '共 4 句、$charCount 字；第 2、4 句押平声韵。';
}

const Map<String, List<String>> _cycles = {
  '5-pingqi-no': ['平平平仄仄', '仄仄仄平平', '仄仄平平仄', '平平仄仄平'],
  '5-pingqi-yes': ['平平仄仄平', '仄仄仄平平', '仄仄平平仄', '平平仄仄平'],
  '5-zeqi-no': ['仄仄平平仄', '平平仄仄平', '平平平仄仄', '仄仄仄平平'],
  '5-zeqi-yes': ['仄仄仄平平', '平平仄仄平', '平平平仄仄', '仄仄仄平平'],
  '7-pingqi-no': ['平平仄仄平平仄', '仄仄平平仄仄平', '仄仄平平平仄仄', '平平仄仄仄平平'],
  '7-pingqi-yes': ['平平仄仄仄平平', '仄仄平平仄仄平', '仄仄平平平仄仄', '平平仄仄仄平平'],
  '7-zeqi-no': ['仄仄平平平仄仄', '平平仄仄仄平平', '平平仄仄平平仄', '仄仄平平仄仄平'],
  '7-zeqi-yes': ['仄仄平平仄仄平', '平平仄仄仄平平', '平平仄仄平平仄', '仄仄平平仄仄平'],
};

RegulatedVersePattern regulatedVersePattern({
  required RegulatedVerseLength length,
  required RegulatedVerseForm form,
  required RegulatedVerseStart start,
  required RegulatedVerseFirstLineRhyme firstLineRhyme,
}) {
  final prefix = '${length.charsPerLine}-${start.name}';
  final firstCycle =
      _cycles['$prefix-${firstLineRhyme == RegulatedVerseFirstLineRhyme.yes ? 'yes' : 'no'}']!;
  final lines = form == RegulatedVerseForm.jueju
      ? List<String>.unmodifiable(firstCycle)
      : List<String>.unmodifiable([...firstCycle, ..._cycles['$prefix-no']!]);
  return RegulatedVersePattern(
    length: length,
    form: form,
    start: start,
    firstLineRhyme: firstLineRhyme,
    lines: lines,
  );
}
