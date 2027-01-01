import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/models/validation_report.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('matches all seven real engine snapshots by input text', () async {
    final adapter = MockValidationAdapter();
    const expected = <EngineSnapshotExample, ValidationStatus>{
      EngineSnapshotExample.passJueju: ValidationStatus.pass,
      EngineSnapshotExample.passQijue: ValidationStatus.pass,
      EngineSnapshotExample.passWulv: ValidationStatus.pass,
      EngineSnapshotExample.passQilv: ValidationStatus.pass,
      EngineSnapshotExample.failSanping: ValidationStatus.fail,
      EngineSnapshotExample.failGuping: ValidationStatus.fail,
      EngineSnapshotExample.pendingDuoyin: ValidationStatus.pending,
    };

    expect(EngineSnapshotExample.values, hasLength(7));
    for (final entry in expected.entries) {
      final text = await adapter.loadSnapshotText(entry.key);
      final report = await adapter.validate(
        text: text,
        profile: ValidationProfile.strict,
      );

      expect(report.status, entry.value, reason: entry.key.id);
      expect(report.input.text, text);
      expect(report.lines, isNotEmpty);
      expect(report.datasetVersion.version, 'fixture-2026-12-30');
    }
  });

  test('matches despite line breaks and punctuation differences', () async {
    final adapter = MockValidationAdapter();
    final report = await adapter.validate(
      text: '白日依山尽\n黄河入海流\n欲穷千里目\n更上一层楼',
      profile: ValidationProfile.strict,
    );

    expect(report.status, ValidationStatus.pass);
    expect(report.recognized?.form, '五言绝句');
  });

  test(
    'applies the selected strictness to both report profile fields',
    () async {
      final adapter = MockValidationAdapter();
      final text = await adapter.loadSnapshotText(
        EngineSnapshotExample.passJueju,
      );

      final report = await adapter.validate(
        text: text,
        profile: ValidationProfile.loose,
      );

      expect(report.profile, ValidationProfile.loose);
      expect(report.input.profile, ValidationProfile.loose);
    },
  );

  test('returns an explicit no-match failure for unknown input', () async {
    final adapter = MockValidationAdapter();

    await expectLater(
      adapter.validate(
        text: '此文本不属于任何内置真实引擎快照',
        profile: ValidationProfile.strict,
      ),
      throwsA(isA<MockSnapshotNotFoundException>()),
    );
  });

  test('can still simulate a recoverable failure', () async {
    final adapter = MockValidationAdapter();
    final text = await adapter.loadSnapshotText(
      EngineSnapshotExample.passJueju,
    );

    await expectLater(
      adapter.validate(
        text: text,
        profile: ValidationProfile.strict,
        simulateFailure: true,
      ),
      throwsA(isA<MockAdapterException>()),
    );
  });
}
