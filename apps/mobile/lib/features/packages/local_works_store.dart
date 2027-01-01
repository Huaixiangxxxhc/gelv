class LocalWorkDraft {
  const LocalWorkDraft({
    required this.id,
    required this.title,
    required this.text,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String text;
  final String updatedAt;

  Map<String, Object?> toJson() {
    return {'id': id, 'title': title, 'text': text, 'updated_at': updatedAt};
  }
}

class LocalReportRecord {
  const LocalReportRecord({
    required this.id,
    required this.title,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String text;
  final String createdAt;

  Map<String, Object?> toJson() {
    return {'id': id, 'title': title, 'text': text, 'created_at': createdAt};
  }
}

class WorksImportResult {
  const WorksImportResult({
    required this.addedWorks,
    required this.skippedWorks,
    required this.addedReports,
    required this.skippedReports,
  });

  final int addedWorks;
  final int skippedWorks;
  final int addedReports;
  final int skippedReports;

  String get summary {
    return '作品新增 $addedWorks、跳过冲突 $skippedWorks（保留本地）；'
        '报告新增 $addedReports、跳过冲突 $skippedReports（保留本地）。';
  }
}

class LocalWorksStore {
  LocalWorksStore({bool seedDemoData = true}) {
    if (seedDemoData) {
      _drafts.add(
        const LocalWorkDraft(
          id: 'draft_demo',
          title: '示例诗稿',
          text: '白日依山尽，黄河入海流。',
          updatedAt: '2026-12-30T00:00:00Z',
        ),
      );
      _reports.add(
        const LocalReportRecord(
          id: 'report_demo',
          title: '示例校验报告摘要',
          text: '五言绝句；状态 pass；数据集 fixture-2026-12-30。',
          createdAt: '2026-12-30T00:00:00Z',
        ),
      );
    }
  }

  final List<LocalWorkDraft> _drafts = [];
  final List<LocalReportRecord> _reports = [];
  int _draftSequence = 1;
  int _reportSequence = 1;

  List<LocalWorkDraft> get works => List.unmodifiable(_drafts);

  List<LocalReportRecord> get reports => List.unmodifiable(_reports);

  LocalWorkDraft saveDraft({
    String? id,
    required String title,
    required String text,
  }) {
    final timestamp = DateTime.now().toUtc().toIso8601String();
    final draft = LocalWorkDraft(
      id: id ?? 'draft_${_draftSequence++}',
      title: title.trim(),
      text: text.trim(),
      updatedAt: timestamp,
    );
    final existingIndex = _drafts.indexWhere((item) => item.id == draft.id);
    if (existingIndex >= 0) {
      _drafts[existingIndex] = draft;
    } else {
      _drafts.insert(0, draft);
    }
    return draft;
  }

  LocalReportRecord saveReport({required String title, required String text}) {
    final report = LocalReportRecord(
      id: 'report_${_reportSequence++}',
      title: title.trim(),
      text: text.trim(),
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    _reports.insert(0, report);
    return report;
  }

  void deleteDraft(String id) {
    _drafts.removeWhere((item) => item.id == id);
  }

  WorksImportResult mergeImported({
    required List<LocalWorkDraft> works,
    required List<LocalReportRecord> reports,
  }) {
    var addedWorks = 0;
    var skippedWorks = 0;
    var addedReports = 0;
    var skippedReports = 0;
    for (final draft in works) {
      if (_drafts.any((item) => item.id == draft.id)) {
        skippedWorks += 1;
      } else {
        _drafts.add(draft);
        addedWorks += 1;
      }
    }
    for (final report in reports) {
      if (_reports.any((item) => item.id == report.id)) {
        skippedReports += 1;
      } else {
        _reports.add(report);
        addedReports += 1;
      }
    }
    return WorksImportResult(
      addedWorks: addedWorks,
      skippedWorks: skippedWorks,
      addedReports: addedReports,
      skippedReports: skippedReports,
    );
  }
}
