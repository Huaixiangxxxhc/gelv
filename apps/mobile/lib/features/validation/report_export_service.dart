import 'dart:convert';

import '../../models/validation_report.dart';
import '../../services/share_service.dart';
import '../settings/api_key_store.dart';

enum ReportExportFormat {
  json('JSON'),
  txt('TXT');

  const ReportExportFormat(this.label);

  final String label;
}

class ReportShareResult {
  const ReportShareResult({required this.text, required this.outcome});

  final String text;
  final ShareOutcome outcome;
}

class ReportExportService {
  ReportExportService({required this.keyStore, required this.shareService});

  final ApiKeyStore keyStore;
  final ShareService shareService;

  Future<String> export(
    ValidationReport report,
    ReportExportFormat format,
  ) async {
    final raw = switch (format) {
      ReportExportFormat.json => buildJson(report),
      ReportExportFormat.txt => buildText(report),
    };
    return keyStore.redactForExport(raw);
  }

  Future<ReportShareResult> share(
    ValidationReport report,
    ReportExportFormat format,
  ) async {
    final text = await export(report, format);
    final outcome = await shareService.shareText(
      text: text,
      subject: '格律校验报告 ${report.reportId ?? report.status.wireValue}',
    );
    return ReportShareResult(text: text, outcome: outcome);
  }

  String buildJson(ValidationReport report, {DateTime? exportedAt}) {
    final payload = <String, Object?>{
      'schema_version': report.schemaVersion,
      'exported_at': (exportedAt ?? DateTime.now().toUtc()).toIso8601String(),
      if (report.reportId != null) 'report_id': report.reportId,
      if (report.generatedAt != null) 'generated_at': report.generatedAt,
      'input': _inputToJson(report.input),
      'status': report.status.wireValue,
      'profile': report.profile.wireValue,
      'recognized': _recognizedToJson(report.recognized),
      'candidates': report.candidates.map(_candidateToJson).toList(),
      'lines': report.lines.map(_lineToJson).toList(),
      'issues': report.issues.map(_issueToJson).toList(),
      'reading_paths': report.readingPaths.map(_pathToJson).toList(),
      'sources': report.sources.map(_sourceToJson).toList(),
      'dataset_version': _datasetToJson(report.datasetVersion),
      if (report.explain != null) 'explain': report.explain,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  String buildText(ValidationReport report, {DateTime? exportedAt}) {
    final buffer = StringBuffer()
      ..writeln('格律校验报告')
      ..writeln(
        '导出时间：${(exportedAt ?? DateTime.now().toUtc()).toIso8601String()}',
      )
      ..writeln('schema_version：${report.schemaVersion}')
      ..writeln('状态：${report.status.label}（${report.status.wireValue}）')
      ..writeln('严格度：${report.profile.label}（${report.profile.wireValue}）');
    final recognized = report.recognized;
    if (recognized != null) {
      buffer
        ..writeln('识别：${recognized.form}')
        ..writeln('格体：${recognized.variantId ?? '未提供'}')
        ..writeln('标准：${recognized.standard ?? '未提供'}')
        ..writeln(
          '置信度：${recognized.confidence == null ? '未提供' : '${(recognized.confidence! * 100).toStringAsFixed(0)}%'}',
        );
    }
    buffer
      ..writeln(
        '数据集：${report.datasetVersion.id} @ ${report.datasetVersion.version}'
        '${report.datasetVersion.schemaVersion == null ? '' : ' · schema ${report.datasetVersion.schemaVersion}'}',
      )
      ..writeln('原文：${report.input.text}');
    if (report.explain != null) {
      buffer..writeln('解释：${report.explain}');
    }
    buffer.writeln('逐句逐字：');
    for (final line in report.lines) {
      buffer.writeln(
        '  第 ${line.index} 句：${line.text} | 平仄 ${line.tones.map((tone) => tone.wireValue).join()}'
        '${line.rhyme == null ? '' : ' | 韵 ${line.rhyme}'}',
      );
    }
    buffer.writeln('问题（${report.issues.length}）：');
    if (report.issues.isEmpty) {
      buffer.writeln('  无');
    } else {
      for (final issue in report.issues) {
        buffer.writeln(
          '  - ${issue.ruleId} | ${issue.severity.wireValue} | '
          '第 ${issue.line ?? '-'} 句第 ${issue.charIndex == null ? '-' : issue.charIndex! + 1} 字 | '
          '期望 ${issue.expected ?? '未提供'} | 实际 ${issue.actual ?? '未提供'} | '
          '${issue.status?.wireValue ?? '未提供'} | ${issue.message}',
        );
      }
    }
    buffer.writeln('读音路径（${report.readingPaths.length}）：');
    for (final path in report.readingPaths) {
      buffer.writeln(
        '  - ${path.label ?? path.pathId} | ${path.status.wireValue} | '
        '${(path.score * 100).toStringAsFixed(0)}% | '
        '违规 ${path.violations.length} 条 | ${path.selection ?? ''}',
      );
    }
    buffer.writeln('来源（${report.sources.length}）：');
    for (final source in report.sources) {
      buffer.writeln(
        '  - ${source.sourceId} | ${source.title ?? ''} | ${source.version ?? ''} | '
        '${source.license ?? ''}',
      );
    }
    return buffer.toString();
  }

  Map<String, Object?> _inputToJson(ValidationInput input) {
    return {
      'text': input.text,
      if (input.genre != null) 'genre': input.genre!.wireValue,
      if (input.profile != null) 'profile': input.profile!.wireValue,
      if (input.rhymeSystem != null) 'rhyme_system': input.rhymeSystem,
      if (input.script != null) 'script': input.script!.wireValue,
      if (input.includeExplain != null) 'include_explain': input.includeExplain,
    };
  }

  Map<String, Object?>? _recognizedToJson(RecognizedForm? form) {
    if (form == null) {
      return null;
    }
    return {
      'genre': form.genre.wireValue,
      'form': form.form,
      if (form.variantId != null) 'variant_id': form.variantId,
      if (form.standard != null) 'standard': form.standard,
      if (form.confidence != null) 'confidence': form.confidence,
    };
  }

  Map<String, Object?> _candidateToJson(Candidate candidate) {
    return {
      if (candidate.genre != null) 'genre': candidate.genre!.wireValue,
      'form': candidate.form,
      if (candidate.variantId != null) 'variant_id': candidate.variantId,
      'score': candidate.score,
      'matched': candidate.matched,
      'conflicts': candidate.conflicts,
    };
  }

  Map<String, Object?> _lineToJson(ValidationLine line) {
    return {
      'index': line.index,
      'text': line.text,
      'tones': line.tones.map((tone) => tone.wireValue).toList(),
      if (line.rhyme != null) 'rhyme': line.rhyme,
      if (line.rhymeGroup != null) 'rhyme_group': line.rhymeGroup,
      'chars': line.chars
          .map(
            (item) => {
              'index': item.index,
              'char': item.char,
              'tone': item.tone.wireValue,
              if (item.pinyin != null) 'pinyin': item.pinyin,
              if (item.rhyme != null) 'rhyme': item.rhyme,
              if (item.ok != null) 'ok': item.ok,
              'candidates': item.candidates
                  .map(
                    (candidate) => {
                      'tone': candidate.tone.wireValue,
                      'pinyin': candidate.pinyin,
                      if (candidate.rhyme != null) 'rhyme': candidate.rhyme,
                      'source_id': candidate.sourceId,
                      if (candidate.confidence != null)
                        'confidence': candidate.confidence,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
      'issue_ids': line.issueIds,
    };
  }

  Map<String, Object?> _issueToJson(Issue issue) {
    return {
      'issue_id': issue.issueId,
      'rule_id': issue.ruleId,
      'rule_type': issue.ruleType,
      'severity': issue.severity.wireValue,
      if (issue.line != null) 'line': issue.line,
      if (issue.charIndex != null) 'char_index': issue.charIndex,
      if (issue.expected != null) 'expected': issue.expected,
      if (issue.actual != null) 'actual': issue.actual,
      'message': issue.message,
      if (issue.suggestion != null) 'suggestion': issue.suggestion,
      if (issue.status != null) 'status': issue.status!.wireValue,
      if (issue.source != null) 'source': _sourceToJson(issue.source!),
    };
  }

  Map<String, Object?> _pathToJson(ReadingPath path) {
    return {
      'path_id': path.pathId,
      if (path.label != null) 'label': path.label,
      'status': path.status.wireValue,
      'score': path.score,
      if (path.selection != null) 'selection': path.selection,
      'chars': path.chars
          .map(
            (item) => {
              'line': item.line,
              'char_index': item.charIndex,
              'char': item.char,
              'tone': item.tone.wireValue,
              'pinyin': item.pinyin,
              if (item.rhyme != null) 'rhyme': item.rhyme,
            },
          )
          .toList(),
      'violations': path.violations,
    };
  }

  Map<String, Object?> _sourceToJson(SourceRef source) {
    return {
      'source_id': source.sourceId,
      if (source.title != null) 'title': source.title,
      if (source.version != null) 'version': source.version,
      if (source.url != null) 'url': source.url,
      if (source.license != null) 'license': source.license,
      if (source.snapshot != null) 'snapshot': source.snapshot,
    };
  }

  Map<String, Object?> _datasetToJson(DatasetVersion dataset) {
    return {
      'id': dataset.id,
      'version': dataset.version,
      if (dataset.schemaVersion != null)
        'schema_version': dataset.schemaVersion,
      if (dataset.checksum != null) 'checksum': dataset.checksum,
    };
  }
}
