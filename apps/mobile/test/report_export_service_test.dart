import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/validation/report_export_service.dart';
import 'package:gelv_mobile/models/validation_report.dart';
import 'package:gelv_mobile/services/share_service.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exports complete JSON and TXT reports with required fields', () async {
    final report = parseValidationReport(
      await rootBundle.loadString('assets/mock/engine/fail_sanping.json'),
    );
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final shareService = RecordingShareService();
    final service = ReportExportService(
      keyStore: keyStore,
      shareService: shareService,
    );

    final jsonText = await service.export(report, ReportExportFormat.json);
    final json = jsonDecode(jsonText) as Map<String, dynamic>;
    for (final key in const [
      'schema_version',
      'exported_at',
      'input',
      'status',
      'recognized',
      'lines',
      'issues',
      'reading_paths',
      'sources',
      'dataset_version',
    ]) {
      expect(json.containsKey(key), isTrue, reason: key);
    }
    expect(json['status'], 'fail');
    expect(json['issues'], hasLength(7));
    expect(json['reading_paths'], hasLength(1));
    expect(json['sources'], hasLength(3));
    expect(
      (json['dataset_version'] as Map<String, dynamic>)['version'],
      'fixture-2026-12-30',
    );

    final text = await service.export(report, ReportExportFormat.txt);
    expect(text, contains('格律校验报告'));
    expect(text, contains('状态：不通过（fail）'));
    expect(text, contains('shi.fixed_tone'));
    expect(text, contains('fixture-2026-12-30'));
    expect(text, contains('ping_shui_106'));
  });

  test(
    'redacts API key material from both formats and shares exported text',
    () async {
      const secret = 'report-export-secret';
      final sourceMap = jsonDecode(
        await rootBundle.loadString('assets/mock/engine/pass_jueju.json'),
      ) as Map<String, dynamic>;
      final input = Map<String, dynamic>.from(sourceMap['input'] as Map);
      input['text'] = 'Authorization: Bearer $secret';
      sourceMap['input'] = input;
      final report = ValidationReport.fromJson(sourceMap);

      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(secret);
      final shareService = RecordingShareService();
      final service = ReportExportService(
        keyStore: keyStore,
        shareService: shareService,
      );

      final jsonText = await service.export(report, ReportExportFormat.json);
      final text = await service.export(report, ReportExportFormat.txt);
      expect(jsonText, isNot(contains(secret)));
      expect(jsonText, contains('[REDACTED]'));
      expect(text, isNot(contains(secret)));
      expect(text, contains('[REDACTED]'));

      final shared = await service.share(report, ReportExportFormat.txt);
      expect(shareService.lastText, shared.text);
      expect(shareService.lastSubject, contains('格律校验报告'));
      expect(shared.outcome, ShareOutcome.shared);
      expect(shared.text, isNot(contains(secret)));
      expect(shared.text, contains('[REDACTED]'));
    },
  );
}
