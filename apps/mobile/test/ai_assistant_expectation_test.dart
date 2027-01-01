import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/adapter_exceptions.dart';
import 'package:gelv_mobile/core/adapters.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/features/assistant/assistant_models.dart';
import 'package:gelv_mobile/features/assistant/rag/llm_client.dart';
import 'package:gelv_mobile/features/assistant/rag/meter_verifier.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_assistant_adapter.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_corpus.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_models.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_prompts.dart';
import 'package:gelv_mobile/features/reference/reference_models.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

const _secret = 'expectation-secret-123456';

class _FakeLlmClient implements LlmClient {
  _FakeLlmClient(this.reply);

  final String reply;
  int calls = 0;
  String? lastSystemPrompt;
  String? lastUserPrompt;

  @override
  Future<String> complete({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    calls++;
    lastSystemPrompt = systemPrompt;
    lastUserPrompt = userPrompt;
    return reply;
  }
}

class _FailingReferenceAdapter implements ReferenceAdapter {
  _FailingReferenceAdapter({this.delay = Duration.zero});

  final Duration delay;
  int calls = 0;

  @override
  Future<ReferenceIndexData> loadAll() async {
    calls++;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    throw AdapterException('在线资料不可达（预期测试）', code: 'REMOTE_TEST');
  }
}

RagDocument _doc(
  String id, {
  String kind = 'spectrum',
  required String title,
  required String text,
}) {
  return RagDocument(
    id: id,
    kind: kind,
    title: title,
    text: text,
    sourceId: 'bundled_test',
    version: 'v1',
    license: 'test-license',
    locator: 'loc:$id',
    trust: 'internal_bundled',
    trustLevel: 'verified',
    untrusted: false,
  );
}

String _groundedReply({
  String answer = '《忆江南》正体为 5 句、27 字 [E1]；平水韵收录“看”字 [E2]；另有又一体 [E3]。',
  List<Map<String, Object>>? claims,
  List<String>? thinkingSteps,
  String confidence = 'high',
}) {
  return jsonEncode({
    'answer': answer,
    'thinking_steps':
        thinkingSteps ??
        ['检索并核对参考资料 [E1][E2][E3]。', '交叉核对词谱格体与韵部信息。', '按证据编号生成回答并完成引用校验。'],
    'claims':
        claims ??
        [
          {
            'text': '《忆江南》正体为 5 句、27 字',
            'evidence_ids': ['E1'],
          },
          {
            'text': '平水韵收录“看”字',
            'evidence_ids': ['E2'],
          },
          {
            'text': '《忆江南》另有又一体',
            'evidence_ids': ['E3'],
          },
        ],
    'confidence': confidence,
  });
}

RagCorpus _threeDocCorpus() {
  return RagCorpus([
    _doc('d1', title: '忆江南·正体', text: '词牌：忆江南；格体：正体；句数：5；字数：27；韵部：下平十三覃。'),
    _doc('d2', title: '忆江南·又一体', text: '词牌：忆江南；格体：又一体；双调 10 句 54 字。'),
    _doc(
      'd3',
      kind: 'rhyme',
      title: '平水韵·下平十三覃',
      text: '韵书：平水韵；韵部：下平十三覃；收字：看、谙、蓝、南。',
    ),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'grounded assistant answer matches expected text and citations',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(_groundedReply());
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: _threeDocCorpus(),
        spectraLoader: BundledSpectraAdapter(),
        referenceLoader: _FailingReferenceAdapter(),
        llmClientFactory: (_) => client,
      );

      final result = await adapter.ask(
        question: '请介绍《忆江南》正体的句数、字数、句式与韵脚，并说明平水韵里“看”字所属韵部。',
      );
      final response = result.response;

      expect(response.status, AssistantStatus.answered);
      expect(
        response.message,
        '《忆江南》正体为 5 句、27 字 [E1]；平水韵收录“看”字 [E2]；另有又一体 [E3]。',
      );
      expect(response.evidence.map((item) => item.evidenceId), [
        'EV-1',
        'EV-2',
        'EV-3',
      ]);
      expect(response.evidence.map((item) => item.title), [
        '忆江南·正体',
        '平水韵·下平十三覃',
        '忆江南·又一体',
      ]);
      expect(response.claims, hasLength(3));
      expect(response.claims[1].evidenceIds, ['EV-2']);
      expect(response.claims[2].evidenceIds, ['EV-3']);
      expect(response.groundingViolation(), isNull);
      expect(response.auditEvidenceCount().isCompliant, isTrue);
      expect(client.calls, 1);
      expect(client.lastSystemPrompt, ragSystemPromptV5);
      expect(client.lastUserPrompt, contains('<item id="E1"'));
      expect(client.lastUserPrompt, contains('<question>'));
      expect(client.lastSystemPrompt, isNot(contains(_secret)));
      expect(client.lastUserPrompt, isNot(contains(_secret)));
      final rag = response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['engine'], 'rag-v1');
      expect(rag['prompt_version'], ragPromptVersion);
      expect(rag['references'], 3);
      expect(rag['evidence_count'], 3);
      expect(rag['thinking_steps'], hasLength(3));
    },
  );

  test(
    'assistant refuses fabricated evidence labels instead of answering',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(
        _groundedReply(
          answer: '《忆江南》正体为 5 句、27 字 [E9]。',
          claims: [
            {
              'text': '《忆江南》正体为 5 句、27 字',
              'evidence_ids': ['E9'],
            },
          ],
        ),
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: _threeDocCorpus(),
        llmClientFactory: (_) => client,
      );

      final result = await adapter.ask(question: '《忆江南》正体有多少句？');
      final response = result.response;

      expect(response.status, AssistantStatus.refused);
      expect(response.claims, isEmpty);
      expect(response.evidence, isEmpty);
      expect(response.message, contains('未能提供可核验引用'));
      expect(response.groundingViolation(), isNull);
      final rag = response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['thinking_steps'], isNotEmpty);
    },
  );

  test(
    'assistant answers with fewer than three cited evidence when sources exist',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(
        _groundedReply(
          answer: '《忆江南》正体为 5 句、27 字 [E1]。',
          claims: [
            {
              'text': '《忆江南》正体为 5 句、27 字',
              'evidence_ids': ['E1'],
            },
            {
              'text': '该格体属于小令',
              'evidence_ids': ['E2'],
            },
          ],
        ),
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: _threeDocCorpus(),
        llmClientFactory: (_) => client,
      );

      final result = await adapter.ask(question: '请说明《忆江南》正体格体。');

      expect(result.response.status, AssistantStatus.answered);
      expect(result.response.message, contains('《忆江南》正体为 5 句、27 字'));
      expect(result.response.message, isNot(contains('引用不足')));
      expect(result.response.message, isNot(contains('无法给出确定回答')));
      expect(result.response.evidence, hasLength(2));
      expect(result.response.claims, hasLength(2));
      expect(result.response.evidence.map((item) => item.evidenceId), [
        'EV-1',
        'EV-2',
      ]);
      expect(result.response.groundingViolation(), isNull);
    },
  );

  test('assistant rejects an answer without inline evidence markers', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    final client = _FakeLlmClient(
      _groundedReply(
        answer: '《忆江南》正体共 5 句、27 字。',
        claims: [
          {
            'text': '《忆江南》正体共 5 句、27 字',
            'evidence_ids': ['E1'],
          },
        ],
      ),
    );
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      corpusOverride: _threeDocCorpus(),
      llmClientFactory: (_) => client,
    );

    final result = await adapter.ask(question: '《忆江南》正体有多少句？');

    expect(result.response.status, AssistantStatus.refused);
    expect(result.response.message, contains('没有标注可核验的资料依据'));
    expect(result.response.claims, isEmpty);
    expect(result.response.evidence, isEmpty);
  });

  test(
    'explicit model refusal returns a friendly, actionable message',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(
        jsonEncode({
          'answer': '',
          'thinking_steps': ['检索到相关资料。', '可用证据不足。', '按无来源规则拒答。'],
          'claims': [],
          'confidence': 'low',
        }),
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: _threeDocCorpus(),
        llmClientFactory: (_) => client,
      );

      final result = await adapter.ask(question: '请说明一个资料中没有的词牌。');

      expect(result.response.status, AssistantStatus.refused);
      expect(result.response.message, contains('暂时无法确认'));
      expect(result.response.message, contains('补充更具体'));
      expect(result.response.claims, isEmpty);
      final rag =
          result.response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['thinking_steps'], hasLength(3));
    },
  );

  test(
    'local meter proofreading ignores title/tune prefix and never calls model',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final corpus = RagCorpus.fromSources(spectra: bundle);
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      var modelCalls = 0;
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        spectraOverride: bundle,
        corpusOverride: corpus,
        llmClientFactory: (_) {
          modelCalls++;
          return _FakeLlmClient(_groundedReply());
        },
      );

      final ciQuestion =
          '请校对格律：\n词牌：忆江南\n作者：白居易\n'
          '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？';
      expect(MeterIntent.isVerificationRequest(ciQuestion), isTrue);
      final ciResult = await adapter.ask(question: ciQuestion);
      final ciRag =
          ciResult.response.structuredData!['rag'] as Map<String, dynamic>;
      final ciVerification = ciRag['verification'] as Map<String, dynamic>;
      expect(
        ciResult.response.status,
        AssistantStatus.answered,
        reason: 'evidence=${ciResult.response.evidence.length}',
      );
      expect(ciRag['engine'], 'local-meter-v1');
      expect(ciVerification['title'], contains('忆江南'));
      expect(ciVerification['lines'], hasLength(5));
      expect((ciVerification['lines'] as List).first['pattern'], '平中仄');
      expect((ciVerification['lines'] as List).first['text'], '江南好');
      expect(ciRag['thinking_steps'], isNotEmpty);
      expect(ciResult.response.evidence.length, inInclusiveRange(1, 5));

      final shiQuestion = '登鹳雀楼\n作者：王之涣\n白日依山尽，黄河入海流。欲穷千里目，更上一层楼。';
      expect(MeterIntent.isVerificationRequest(shiQuestion), isTrue);
      final shiResult = await adapter.ask(question: shiQuestion);
      final shiRag =
          shiResult.response.structuredData!['rag'] as Map<String, dynamic>;
      final shiVerification = shiRag['verification'] as Map<String, dynamic>;
      expect(shiVerification['genre'], 'shi');
      expect(shiVerification['lines'], hasLength(4));
      expect(shiVerification['title'], contains('五言绝句'));

      final duoyinResult = await adapter.ask(
        question: '请校对格律：孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。',
      );
      final duoyinRag =
          duoyinResult.response.structuredData!['rag'] as Map<String, dynamic>;
      final duoyinVerification =
          duoyinRag['verification'] as Map<String, dynamic>;
      final duoyinLines = duoyinVerification['lines'] as List;
      expect((duoyinLines[0] as Map<String, dynamic>)['rhyme'], '上平十四寒');
      expect((duoyinLines[2] as Map<String, dynamic>)['rhyme'], isNull);
      expect(
        (duoyinLines[3] as Map<String, dynamic>)['rhyme'],
        '上平十四寒 / 去声十五翰',
      );
      expect(
        (duoyinVerification['polyphone_notes'] as List).join('\n'),
        contains('韵脚“看”'),
      );
      expect(duoyinResult.response.evidence.length, inInclusiveRange(1, 5));
      expect(modelCalls, 0);
    },
  );

  test('local proofreading bypasses slow online reference loading', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    final reference = _FailingReferenceAdapter(
      delay: const Duration(seconds: 5),
    );
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      spectraLoader: BundledSpectraAdapter(),
      referenceLoader: reference,
      llmClientFactory: (_) => throw StateError('本地校对不应调用模型'),
    );
    final sw = Stopwatch()..start();
    final result = await adapter.ask(
      question:
          '请校对格律：\n登鹳雀楼\n作者：王之涣\n'
          '白日依山尽，黄河入海流。欲穷千里目，更上一层楼。',
    );
    sw.stop();
    final rag = result.response.structuredData!['rag'] as Map<String, dynamic>;
    expect(rag['engine'], 'local-meter-v1');
    expect(reference.calls, 0);
    expect(sw.elapsedMilliseconds, lessThan(2500));
  });

  test('slow online reference does not block the first RAG answer', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    final reference = _FailingReferenceAdapter(
      delay: const Duration(milliseconds: 1800),
    );
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      spectraLoader: BundledSpectraAdapter(),
      referenceLoader: reference,
      llmClientFactory: (_) => _FakeLlmClient(_groundedReply()),
    );
    final sw = Stopwatch()..start();
    final result = await adapter.ask(
      question: '请介绍《忆江南》正体的句数、字数、句式与韵脚，并说明平水韵里“看”字所属韵部。',
    );
    sw.stop();
    expect(result.response.status, AssistantStatus.answered);
    expect(sw.elapsedMilliseconds, lessThan(3000));
    final rag = result.response.structuredData!['rag'] as Map<String, dynamic>;
    expect(rag['corpus_documents'], 2347);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(reference.calls, 1);
  });

  test(
    'semantic RAG answer uses expected retrieved evidence and output',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final corpus = RagCorpus.fromSources(spectra: bundle);
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(
        _groundedReply(
          answer: '根据语义检索，最相关的是韵表、词谱与典故资料 [E1][E2][E3]。',
          claims: [
            {
              'text': '最相关的是韵表、词谱与典故资料',
              'evidence_ids': ['E1', 'E2', 'E3'],
            },
          ],
        ),
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        spectraOverride: bundle,
        corpusOverride: corpus,
        llmClientFactory: (_) => client,
      );

      final result = await adapter.ask(question: '银河系黑洞质量');

      expect(result.response.status, AssistantStatus.answered);
      expect(result.response.message, '根据语义检索，最相关的是韵表、词谱与典故资料 [E1][E2][E3]。');
      expect(result.response.evidence, hasLength(3));
      expect(client.calls, 1);
      expect(client.lastUserPrompt, contains('<item id="E1"'));
      expect(client.lastUserPrompt, contains('<item id="E3"'));
      final rag =
          result.response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['corpus_documents'], 2347);
      expect(rag['references'], greaterThan(5));
    },
  );
}
