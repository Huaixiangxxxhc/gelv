import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_corpus.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_models.dart';
import 'package:gelv_mobile/mock/reference_mock_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'includes bundled 806 tunes / 2241 spectra and 106 rhyme groups',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final corpus = RagCorpus.fromSources(spectra: bundle);

      expect(corpus.documents.length, 2347);
      expect(corpus.kindCounts['spectrum'], 2241);
      expect(corpus.kindCounts['rhyme'], 106);
      expect(corpus.kindCounts['poetry'], isNull);
      expect(corpus.hasOnlineDocuments, isFalse);
      expect(
        corpus.documents
            .where((doc) => doc.isBundled)
            .every(
              (doc) =>
                  !doc.untrusted &&
                  doc.trust == 'internal_bundled' &&
                  doc.trustLevel == 'verified',
            ),
        isTrue,
      );
      expect(corpus.search('   '), isEmpty);
    },
  );

  test('ranks 忆江南正体 first and finds 看 in Ping Shui rhyme groups', () async {
    final bundle = await BundledSpectraAdapter().loadAll();
    final corpus = RagCorpus.fromSources(spectra: bundle);

    final tuneHits = corpus.search('忆江南正体');
    expect(tuneHits, isNotEmpty);
    expect(tuneHits.first.document.kind, 'spectrum');
    expect(tuneHits.first.document.title, contains('忆江南'));
    expect(tuneHits.first.document.title, contains('正体'));
    expect(tuneHits.first.document.text, contains('正体'));
    expect(tuneHits.first.document.text, contains('忆江南'));
    expect(tuneHits.length, greaterThanOrEqualTo(3));

    final rhymeHits = corpus.search('平水韵 看', limit: 20);
    expect(
      rhymeHits.any(
        (hit) =>
            hit.document.kind == 'rhyme' &&
            hit.document.text.contains('平水韵') &&
            hit.document.text.contains('看'),
      ),
      isTrue,
    );
  });

  test(
    'marks online poetry / lexicon / tongjiazi / allusion as untrusted',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final reference = await ReferenceMockAdapter().loadAll();
      final corpus = RagCorpus.fromSources(
        spectra: bundle,
        reference: reference,
      );

      expect(corpus.kindCounts['poetry'], greaterThan(0));
      expect(corpus.kindCounts['lexicon'], 10);
      expect(corpus.kindCounts['tongjiazi'], 3);
      expect(corpus.kindCounts['allusion'], 2);
      expect(corpus.hasOnlineDocuments, isTrue);
      expect(corpus.documents.length, greaterThan(2347));

      final online = corpus.documents.where((doc) => !doc.isBundled).toList();
      expect(online, isNotEmpty);
      for (final doc in online) {
        expect(doc.untrusted, isTrue, reason: doc.id);
        expect(doc.trust, 'untrusted_external', reason: doc.id);
        expect(doc.trustLevel, 'untrusted', reason: doc.id);
      }

      final poetryHits = corpus.search('静夜思');
      expect(poetryHits.any((hit) => hit.document.kind == 'poetry'), isTrue);
    },
  );

  test(
    'semantic fallback returns nearest related docs without literal overlap',
    () {
      final corpus = RagCorpus([
        const RagDocument(
          id: 'rhyme:test',
          kind: 'rhyme',
          title: '平水韵·一东',
          text: '韵书：平水韵；韵部：一东；声调：平；押韵示例：东同中空。',
          sourceId: 'ping_shui_106',
          version: 'v1',
          license: 'public-domain',
          trust: 'internal_bundled',
          trustLevel: 'verified',
          untrusted: false,
        ),
        const RagDocument(
          id: 'allusion:test',
          kind: 'allusion',
          title: '典故·破釜沉舟',
          text: '典故：破釜沉舟；典源：项羽渡河后沉船破釜。',
          sourceId: 'test',
          version: 'v1',
          license: 'MIT',
          trust: 'internal_bundled',
          trustLevel: 'verified',
          untrusted: false,
        ),
      ]);

      final hits = corpus.search('读音高低怎么判断');
      expect(hits, isNotEmpty);
      expect(hits.first.document.id, 'rhyme:test');
      expect(hits.first.semanticScore, greaterThan(0));
    },
  );

  test('semantic retrieval returns top related docs for unrelated full-corpus query', () async {
    final bundle = await BundledSpectraAdapter().loadAll();
    final corpus = RagCorpus.fromSources(spectra: bundle);

    final hits = corpus.search('银河系黑洞质量');
    expect(hits, isNotEmpty);
    expect(hits.first.semanticScore, greaterThan(0));
  });
}
