import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/adapter_exceptions.dart';
import 'package:gelv_mobile/core/adapters.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/features/assistant/assistant_models.dart';
import 'package:gelv_mobile/features/assistant/rag/llm_client.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_assistant_adapter.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_corpus.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_models.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_prompts.dart';
import 'package:gelv_mobile/features/reference/reference_models.dart';
import 'package:gelv_mobile/features/settings/ai_provider_config_store.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

const String _secret = 'test-secret-123456789';
const String _groundedQuestion = '请介绍《忆江南》正体的句数、字数、句式与韵脚，并说明平水韵里“看”字所属韵部。';

RagDocument _doc(
  String id, {
  String kind = 'spectrum',
  String text = '测试词牌：测试格；平仄：平；韵部：测试韵；句数：5；字数：27。',
  bool online = false,
}) {
  return RagDocument(
    id: id,
    kind: kind,
    title: '测试词牌·$id',
    text: text,
    sourceId: online ? 'external_test' : 'bundled_test',
    version: 'v1',
    license: 'test-license',
    locator: 'loc:$id',
    trust: online ? 'untrusted_external' : 'internal_bundled',
    trustLevel: online ? 'untrusted' : 'verified',
    untrusted: online,
  );
}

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
  int calls = 0;

  @override
  Future<ReferenceIndexData> loadAll() async {
    calls++;
    throw const AdapterException('在线资料库不可达（测试）', code: 'REMOTE_TEST');
  }
}

String _groundedReply({
  String answer = '《忆江南》正体为 5 句、27 字 [E1]；另有又一体 [E2]；平水韵收录“看”字 [E3]。',
  List<Map<String, Object>>? claims,
  String confidence = 'high',
}) {
  return jsonEncode({
    'answer': answer,
    'thinking_steps': [
      '检索并核对参考资料 [E1][E2][E3]。',
      '交叉核对正体、变体与韵部信息，排除无引用主张。',
      '按证据编号生成回答并完成引用校验。',
    ],
    'claims':
        claims ??
        [
          {
            'text': '《忆江南》正体为 5 句、27 字',
            'evidence_ids': ['E1'],
          },
          {
            'text': '《忆江南》还有又一体',
            'evidence_ids': ['E2'],
          },
          {
            'text': '平水韵收录“看”字',
            'evidence_ids': ['[E3]'],
          },
        ],
    'confidence': confidence,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'answers with grounded bundled RAG evidence and retries online next ask',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final reference = _FailingReferenceAdapter();
      String? seenSecret;
      var client = _FakeLlmClient(_groundedReply());

      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        spectraLoader: BundledSpectraAdapter(),
        referenceLoader: reference,
        llmClientFactory: (secret) {
          seenSecret = secret;
          client = _FakeLlmClient(_groundedReply());
          return client;
        },
        clock: () => DateTime.utc(2026, 12, 30, 12),
      );

      final result = await adapter.ask(question: _groundedQuestion);
      final response = result.response;

      expect(response.status, AssistantStatus.answered);
      expect(response.evidence.length, 3);
      expect(response.evidence.map((item) => item.evidenceId), [
        'EV-1',
        'EV-2',
        'EV-3',
      ]);
      expect(response.claims, hasLength(3));
      expect(response.claims[2].evidenceIds, ['EV-3']);
      expect(response.groundingViolation(), isNull);
      expect(response.auditEvidenceCount().isCompliant, isTrue);
      expect(response.requiresEvidence, isTrue);
      expect(response.unsupportedClaimsAllowed, isFalse);
      expect(response.promptIsolation.instructionIsolation, isTrue);
      expect(
        response.evidence.every((item) => item.snapshot == 'bundled'),
        isTrue,
      );
      expect(response.evidence.every((item) => !item.untrusted), isTrue);
      expect(response.evidence.first.quoteChars, lessThanOrEqualTo(160));
      expect(
        response.evidence.first.quoteChars,
        response.evidence.first.quote.runes.length,
      );
      expect(response.evidence.first.retrievedAt, '2026-12-30T12:00:00.000Z');

      expect(seenSecret, _secret);
      expect(client.lastSystemPrompt, ragSystemPromptV5);
      expect(client.lastUserPrompt, contains('<evidence>'));
      expect(client.lastUserPrompt, contains('id="E1"'));
      expect(
        client.lastUserPrompt,
        contains('<question>$_groundedQuestion</question>'),
      );
      expect(client.lastUserPrompt, isNot(contains(_secret)));
      expect(client.lastSystemPrompt, isNot(contains(_secret)));

      final rag = response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['engine'], 'rag-v1');
      expect(rag['prompt_version'], ragPromptVersion);
      expect(rag['thinking_steps'], hasLength(3));
      expect((rag['thinking_steps'] as List).first, contains('检索并核对参考资料'));
      expect(rag['corpus_documents'], 2347);
      expect(rag['references'], greaterThan(5));
      expect(rag['evidence_count'], 3);
      expect(rag['online_available'], isFalse);
      expect(rag['online_error'], contains('不可达'));
      expect(result.catalog.version, ragPromptVersion);
      expect(result.catalog.toolNames, contains('rag_retrieve'));

      expect(reference.calls, 1);
      final second = await adapter.ask(question: _groundedQuestion);
      expect(second.response.status, AssistantStatus.answered);
      expect(reference.calls, 2, reason: '在线拉取失败不应缓存，下一次提问需要重试');
    },
  );

  test(
    'drops fabricated evidence_ids and still answers with remaining evidence',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final reply = _groundedReply(
        answer: '可核验回答 [E1] [E2]。',
        claims: [
          {
            'text': '有效主张一',
            'evidence_ids': ['E1'],
          },
          {
            'text': '有效主张二',
            'evidence_ids': ['【E2】'],
          },
          {
            'text': '伪造编号主张',
            'evidence_ids': ['E9'],
          },
        ],
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: RagCorpus([_doc('d1'), _doc('d2'), _doc('d3')]),
        llmClientFactory: (_) => _FakeLlmClient(reply),
      );
      final result = await adapter.ask(question: '测试词牌');

      expect(result.response.status, AssistantStatus.answered);
      expect(result.response.evidence.map((item) => item.evidenceId), [
        'EV-1',
        'EV-2',
      ]);
      expect(result.response.claims, hasLength(2));
      expect(result.response.message, '可核验回答 [E1] [E2]。');
      expect(result.response.message, isNot(contains('引用不足')));
      expect(result.response.groundingViolation(), isNull);
      expect(result.response.auditEvidenceCount().isCompliant, isTrue);
    },
  );

  test('refuses when answer cites a non-existent evidence label', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    final client = _FakeLlmClient(
      _groundedReply(answer: '回答引用了不存在的编号 [E9] [E1]。'),
    );
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      corpusOverride: RagCorpus([_doc('d1'), _doc('d2'), _doc('d3')]),
      llmClientFactory: (_) => client,
    );
    final result = await adapter.ask(question: '测试词牌');

    expect(result.response.status, AssistantStatus.refused);
    expect(result.response.claims, isEmpty);
    expect(result.response.message, contains('未提供的资料编号'));
    expect(result.response.groundingViolation(), isNull);
  });

  test(
    'refuses on malformed model JSON without leaking unsourced claims',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: RagCorpus([_doc('d1'), _doc('d2'), _doc('d3')]),
        llmClientFactory: (_) => _FakeLlmClient('not a json response'),
      );
      final result = await adapter.ask(question: '测试词牌');

      expect(result.response.status, AssistantStatus.refused);
      expect(result.response.claims, isEmpty);
      expect(result.response.evidence, isEmpty);
      expect(result.response.message, contains('格式异常'));
      expect(result.response.groundingViolation(), isNull);
      final rag =
          result.response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['thinking_steps'], isNotEmpty);
    },
  );

  test('answers with fewer than 3 references instead of refusing', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    var factoryCalls = 0;
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      corpusOverride: RagCorpus([_doc('d1'), _doc('d2')]),
      llmClientFactory: (_) {
        factoryCalls++;
        return _FakeLlmClient(
          _groundedReply(
            answer: '根据两条资料可确认 [E1] [E2]。',
            claims: [
              {
                'text': '主张一',
                'evidence_ids': ['E1'],
              },
              {
                'text': '主张二',
                'evidence_ids': ['E2'],
              },
            ],
          ),
        );
      },
    );
    final result = await adapter.ask(question: '测试词牌');

    expect(result.response.status, AssistantStatus.answered);
    expect(result.response.claims, hasLength(2));
    expect(result.response.evidence, hasLength(2));
    expect(result.response.message, contains('根据两条资料可确认'));
    expect(factoryCalls, 1);
    final rag = result.response.structuredData!['rag'] as Map<String, dynamic>;
    expect(rag['online_available'], isFalse);
    expect(rag['prompt_version'], ragPromptVersion);
    expect(rag['thinking_steps'], isNotEmpty);
  });

  test('fails closed with NO_API_KEY when secure store has no key', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    var factoryCalls = 0;
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      corpusOverride: RagCorpus([_doc('d1'), _doc('d2'), _doc('d3')]),
      llmClientFactory: (_) {
        factoryCalls++;
        return _FakeLlmClient(_groundedReply());
      },
    );

    await expectLater(
      adapter.ask(question: '测试词牌'),
      throwsA(
        isA<AdapterException>().having((e) => e.code, 'code', 'NO_API_KEY'),
      ),
    );
    expect(factoryCalls, 0);
  });

  test(
    'marks online evidence untrusted and reports online_available',
    () async {
      final keyStore = ApiKeyStore(InMemorySecureStore());
      await keyStore.saveKey(_secret);
      final client = _FakeLlmClient(
        _groundedReply(
          answer: '综合三条资料 [E1] [E2] [E3]。',
          claims: [
            {
              'text': '主张一',
              'evidence_ids': ['E1'],
            },
            {
              'text': '主张二',
              'evidence_ids': ['E2'],
            },
            {
              'text': '主张三',
              'evidence_ids': ['E3'],
            },
          ],
        ),
      );
      final adapter = RagAssistantAdapter(
        keyStore: keyStore,
        corpusOverride: RagCorpus([
          _doc('d1', text: '测试词牌一：测试格；平仄：平。'),
          _doc('d2', text: '测试词牌二：测试格；平仄：仄。'),
          _doc(
            'd3',
            kind: 'allusion',
            text: '测试典故：测试词牌来自外部在线资料。',
            online: true,
          ),
        ]),
        llmClientFactory: (_) => client,
      );
      final result = await adapter.ask(question: '测试词牌');

      expect(result.response.status, AssistantStatus.answered);
      expect(result.response.evidence, hasLength(3));
      final online = result.response.evidence.last;
      expect(online.isUntrustedExternal, isTrue);
      expect(online.untrusted, isTrue);
      expect(online.trustLevel, 'untrusted');
      expect(online.snapshot, 'remote');
      expect(online.instructionIsolation, isTrue);
      expect(result.response.groundingViolation(), isNull);
      final rag =
          result.response.structuredData!['rag'] as Map<String, dynamic>;
      expect(rag['online_available'], isTrue);
      expect(rag['confidence'], 'high');
      expect((rag['kinds'] as Map<String, dynamic>)['allusion'], 1);
    },
  );

  test('uses saved provider Base URL and model for model requests', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? receivedPath;
    Map<String, dynamic>? receivedBody;
    server.listen((request) async {
      receivedPath = request.uri.path;
      final raw = await utf8.decoder.bind(request).join();
      receivedBody = jsonDecode(raw) as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': _groundedReply(
                  answer: '综合三条资料 [E1] [E2] [E3]。',
                  claims: [
                    {
                      'text': '主张一',
                      'evidence_ids': ['E1'],
                    },
                    {
                      'text': '主张二',
                      'evidence_ids': ['E2'],
                    },
                    {
                      'text': '主张三',
                      'evidence_ids': ['E3'],
                    },
                  ],
                ),
              },
            },
          ],
        }),
      );
      await request.response.close();
    });
    final tempDir = await Directory.systemTemp.createTemp('gelv-rag-config-');
    addTearDown(() => tempDir.delete(recursive: true));
    final configStore = AiProviderConfigStore(
      directoryProvider: () async => tempDir,
    );
    await configStore.save(
      AiProviderConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        model: 'custom-model',
      ),
    );
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      providerConfigStore: configStore,
      corpusOverride: RagCorpus([
        _doc('d1', text: '测试词牌一：测试格；平仄：平。'),
        _doc('d2', text: '测试词牌二：测试格；平仄：仄。'),
        _doc('d3', text: '测试词牌三：测试格；平仄：中。'),
      ]),
    );

    final result = await adapter.ask(question: '测试词牌');

    expect(result.response.status, AssistantStatus.answered);
    expect(receivedPath, '/v1/chat/completions');
    expect(receivedBody?['model'], 'custom-model');
  });

  test('fails closed when no provider Base URL is configured', () async {
    final keyStore = ApiKeyStore(InMemorySecureStore());
    await keyStore.saveKey(_secret);
    var factoryCalls = 0;
    final adapter = RagAssistantAdapter(
      keyStore: keyStore,
      providerConfigStore: AiProviderConfigStore.inMemory(),
      corpusOverride: RagCorpus([_doc('d1'), _doc('d2'), _doc('d3')]),
      llmClientFactory: (_) {
        factoryCalls++;
        return _FakeLlmClient(_groundedReply());
      },
    );

    await expectLater(
      adapter.ask(question: '测试词牌'),
      throwsA(
        isA<AdapterException>().having(
          (e) => e.code,
          'code',
          'AI_PROVIDER_NOT_CONFIGURED',
        ),
      ),
    );
    expect(factoryCalls, 0);
  });
}
