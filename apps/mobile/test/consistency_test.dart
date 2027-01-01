import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/validation/validation_page.dart';
import 'package:gelv_mobile/mock/mock_validation_adapter.dart';
import 'package:gelv_mobile/models/validation_report.dart';
import 'package:gelv_mobile/theme/app_theme.dart';

Map<String, Object?> _summary(ValidationReport report) {
  return {
    'status': report.status.wireValue,
    'variant_id': report.recognized?.variantId,
    'lines': report.lines.length,
    'issues': [
      for (final issue in report.issues)
        {
          'rule_id': issue.ruleId,
          'line': issue.line,
          'char_index': issue.charIndex,
        },
    ],
    'reading_paths': [
      for (final path in report.readingPaths)
        {'status': path.status.wireValue, 'score': path.score},
    ],
    'sources': [for (final source in report.sources) source.sourceId],
    'dataset_version': {
      'id': report.datasetVersion.id,
      'version': report.datasetVersion.version,
      'schema_version': report.datasetVersion.schemaVersion,
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'client editor flow matches all seven core consistency cases at mobile and desktop sizes',
    (tester) async {
      final root = Directory.current.parent.parent;
      final casesFile = File('${root.path}/tests/consistency/cases.json');
      final casesDoc =
          jsonDecode(casesFile.readAsStringSync()) as Map<String, dynamic>;
      final cases = (casesDoc['cases'] as List).cast<Map<String, dynamic>>();
      expect(cases, hasLength(7));

      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final resultsByViewport = <String, Map<String, Map<String, Object?>>>{};
      for (final viewport in const <String, Size>{
        'mobile': Size(390, 844),
        'desktop': Size(1280, 800),
      }.entries) {
        tester.view.physicalSize = viewport.value;
        final adapter = MockValidationAdapter();
        await tester.runAsync(() async {
          for (final example in EngineSnapshotExample.values) {
            await adapter.loadSnapshotText(example);
          }
        });

        ValidationReport? captured;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ValidationPage(
                key: ValueKey(viewport.key),
                adapter: adapter,
                onReport: (report) => captured = report,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final viewportResults = <String, Map<String, Object?>>{};
        for (final item in cases) {
          captured = null;
          await tester.enterText(
            find.byKey(const Key('validation-text-field')),
            item['text']! as String,
          );
          await tester.pump();
          final validateButton = find.byKey(
            const Key('validate-submit-button'),
          );
          await tester.ensureVisible(validateButton);
          await tester.pumpAndSettle();
          await tester.tap(validateButton);
          await tester.pumpAndSettle();
          expect(captured, isNotNull, reason: '${viewport.key}/${item['id']}');

          final report = captured!;
          final expected = item['expected']! as Map<String, dynamic>;
          final snapshot = jsonDecode(
            File(
              '${root.path}/crates/metre-core/tests/snapshots/${item['snapshot']}',
            ).readAsStringSync(),
          ) as Map<String, dynamic>;
          final snapshotDataset =
              snapshot['dataset_version']! as Map<String, dynamic>;

          expect(
            report.status.wireValue,
            expected['status'],
            reason: '${viewport.key}/${item['id']}/status',
          );
          expect(
            report.recognized?.variantId,
            expected['variant_id'],
            reason: '${viewport.key}/${item['id']}/variant_id',
          );
          expect(
            report.lines.length,
            expected['lines'],
            reason: '${viewport.key}/${item['id']}/lines',
          );
          expect(
            [
              for (final issue in report.issues)
                {
                  'rule_id': issue.ruleId,
                  'line': issue.line,
                  'char_index': issue.charIndex,
                },
            ],
            expected['issues'],
            reason: '${viewport.key}/${item['id']}/issues',
          );
          final expectedPaths = (expected['reading_paths'] as List)
              .cast<Map<String, dynamic>>();
          expect(
            report.readingPaths,
            hasLength(expectedPaths.length),
            reason: '${viewport.key}/${item['id']}/reading_paths.length',
          );
          for (var index = 0; index < expectedPaths.length; index++) {
            expect(
              report.readingPaths[index].status.wireValue,
              expectedPaths[index]['status'],
            );
            expect(
              report.readingPaths[index].score,
              closeTo((expectedPaths[index]['score'] as num).toDouble(), 1e-9),
            );
          }
          expect(
            report.datasetVersion.id,
            snapshotDataset['id'],
            reason: '${viewport.key}/${item['id']}/dataset.id',
          );
          expect(
            report.datasetVersion.version,
            snapshotDataset['version'],
            reason: '${viewport.key}/${item['id']}/dataset.version',
          );
          expect(
            report.datasetVersion.schemaVersion,
            snapshotDataset['schema_version'],
            reason: '${viewport.key}/${item['id']}/dataset.schema',
          );
          expect(
            [for (final source in report.sources) source.sourceId],
            expected['sources'],
            reason: '${viewport.key}/${item['id']}/sources',
          );
          viewportResults[item['id']! as String] = _summary(report);
        }
        resultsByViewport[viewport.key] = viewportResults;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }

      expect(resultsByViewport['mobile'], resultsByViewport['desktop']);
    },
  );
}
