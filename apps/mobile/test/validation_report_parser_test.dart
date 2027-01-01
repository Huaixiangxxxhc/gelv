import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/models/validation_report.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses the pass sample with all contract fields', () async {
    final raw = await rootBundle.loadString(
      'assets/mock/validation-report.pass.json',
    );
    final report = parseValidationReport(raw);

    expect(report.schemaVersion, '1.0.0');
    expect(report.status, ValidationStatus.pass);
    expect(report.profile, ValidationProfile.strict);
    expect(report.recognized?.form, '五言绝句');
    expect(report.recognized?.confidence, 0.99);
    expect(report.lines, hasLength(4));
    expect(report.lines.last.chars.first.char, '更');
    expect(report.lines.last.chars.first.candidates, hasLength(2));
    expect(report.sources, hasLength(3));
    expect(report.datasetVersion.id, 'poetry-core');
    expect(report.datasetVersion.version, '2026.12.1');
  });

  test('parses fail issues and reading path fields', () async {
    final raw = await rootBundle.loadString(
      'assets/mock/validation-report.fail.json',
    );
    final report = parseValidationReport(raw);

    expect(report.status, ValidationStatus.fail);
    expect(report.issues, hasLength(4));
    expect(report.issues.first.ruleId, 'shi.wuyan.jueju.line3.fixed_tone');
    expect(report.issues.first.severity, Severity.error);
    expect(report.issues.first.expected, '仄');
    expect(report.issues.first.actual, '平');
    expect(report.issues.first.status, IssueStatus.confirmed);
    expect(report.readingPaths.single.status, PathStatus.invalid);
    expect(report.readingPaths.single.violations, contains('iss_4'));
  });

  test('parses pending polyphone candidates and two paths', () async {
    final raw = await rootBundle.loadString(
      'assets/mock/validation-report.pending.json',
    );
    final report = parseValidationReport(raw);

    expect(report.status, ValidationStatus.pending);
    expect(report.readingPaths, hasLength(2));
    expect(
      report.issues.any((issue) => issue.status == IssueStatus.pending),
      isTrue,
    );
    final lastChar = report.lines.last.chars.last;
    expect(lastChar.char, '看');
    expect(lastChar.tone, Tone.unknown);
    expect(lastChar.candidates, hasLength(2));
    expect(lastChar.candidates.first.rhyme, '上平十四寒');
  });

  test('rejects a fail report without an error issue', () {
    final invalid = <String, dynamic>{
      'schema_version': '1.0.0',
      'input': <String, dynamic>{'text': '测试'},
      'status': 'fail',
      'profile': 'strict',
      'recognized': null,
      'candidates': <dynamic>[],
      'lines': [
        <String, dynamic>{
          'index': 1,
          'text': '测',
          'tones': ['平'],
        },
      ],
      'issues': <dynamic>[],
      'reading_paths': <dynamic>[],
      'sources': <dynamic>[],
      'dataset_version': <String, dynamic>{'id': 'fixture', 'version': '1'},
    };

    expect(() => ValidationReport.fromJson(invalid), throwsFormatException);
  });
}
