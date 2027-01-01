import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('merges poetry by work_id and keeps both source versions', () async {
    final data = await ReferenceMockAdapter().loadAll();

    expect(data.manifest.poetryRecords, 4);
    expect(data.poetryWorks, hasLength(2));
    final jingyesi = data.poetryWorks.firstWhere((work) => work.title == '静夜思');
    expect(jingyesi.author, '李白');
    expect(jingyesi.versions, hasLength(2));
    expect(jingyesi.versions.map((item) => item.sourceId).toSet(), {
      'shici_puppylab',
      'chinese_poetry',
    });
    final luzhai = data.poetryWorks.firstWhere((work) => work.title == '鹿柴');
    expect(luzhai.versions, hasLength(2));
    expect(luzhai.versions.map((item) => item.license).toSet(), {
      'MIT',
      'Apache-2.0',
    });
  });

  test('separates lexicon layers, allusion records, and tongjiazi', () async {
    final data = await ReferenceMockAdapter().loadAll();

    expect(data.manifest.lexiconRecords, 13);
    expect(data.lexiconRecords.where((item) => item.isOriginal), hasLength(3));
    expect(data.lexiconRecords.where((item) => item.isCurated), hasLength(7));
    expect(data.tongjiaziRecords, hasLength(3));
    expect(data.allusionRecords, hasLength(2));

    final groups = data.lexiconGroups;
    final kan = groups.firstWhere((group) => group.headword == '看');
    expect(kan.originals, isEmpty);
    expect(kan.curated, hasLength(2));
    expect(kan.curated.every((item) => item.reviewStatus == 'pending'), isTrue);
    expect(kan.curated.every((item) => item.license == 'CC-BY-SA-4.0'), isTrue);
    expect(kan.curated.expand((item) => item.evidenceIds), hasLength(2));

    final shan = groups.firstWhere((group) => group.headword == '山');
    expect(shan.originals, hasLength(1));
    expect(shan.originals.single.sourceId, 'zh_wikisource');
    expect(shan.originals.single.text, contains('山，宣也'));
    expect(shan.curated, hasLength(1));
  });

  test('loads sourced allusions and tongjiazi citations', () async {
    final data = await ReferenceMockAdapter().loadAll();

    final allusion = data.allusionRecords.firstWhere(
      (item) => item.headword == '破釜沉舟',
    );
    expect(allusion.allusionFact, contains('项羽渡河后沉船破釜'));
    expect(allusion.persons, contains('项羽'));
    expect(allusion.places, contains('渡河处'));
    expect(allusion.citations.single.work, '史记');
    expect(allusion.citations.single.evidenceId, isNotEmpty);

    final relation = data.tongjiaziRecords.firstWhere(
      (item) => item.headword == '知→智',
    );
    expect(relation.meaningText, contains('古音相近'));
    expect(relation.citations.single.quote, contains('知之为知之'));
    expect(relation.sourceId, 'tongjiazi_resources');
    expect(relation.reviewStatus, 'pending');
  });

  test('can simulate a reference load failure', () async {
    await expectLater(
      ReferenceMockAdapter(simulateFailure: true).loadAll(),
      throwsA(isA<ReferenceMockException>()),
    );
  });
}
