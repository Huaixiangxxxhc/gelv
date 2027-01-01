import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/adapter_exceptions.dart';
import '../core/adapters.dart';
import '../core/mock_runtime_guard.dart';
import '../data/bundled_spectra_adapter.dart';
import '../features/assistant/assistant_models.dart';
import '../features/assistant/rag/meter_verifier.dart';
import '../features/assistant/rag/rag_corpus.dart';
import '../features/assistant/rag/rag_prompts.dart';
import '../features/spectra/spectra_models.dart';
import 'mock_validation_adapter.dart';

export '../features/assistant/assistant_models.dart' show AssistantScenario;

class AssistantGroundingException extends AdapterException {
  const AssistantGroundingException(String message)
    : super(message, code: 'GROUNDING_VIOLATION');
}

class _LoadedAssistantSamples {
  const _LoadedAssistantSamples({
    required this.grounded,
    required this.refusal,
    required this.externalEvidence,
    required this.toolEvidence,
    required this.catalog,
  });

  final AssistantResponse grounded;
  final AssistantResponse refusal;
  final EvidenceItem externalEvidence;
  final EvidenceItem toolEvidence;
  final AssistantCatalogInfo catalog;
}

class MockAssistantAdapter implements AssistantAdapter {
  static const String kMockSentinel = 'GELV_MOCK_SENTINEL_7f3c';

  MockAssistantAdapter({AssetBundle? assetBundle})
    : _assetBundle = assetBundle ?? rootBundle {
    MockRuntimeGuard.assertAllowed('MockAssistantAdapter');
  }

  final AssetBundle _assetBundle;
  _LoadedAssistantSamples? _cache;
  RagCorpus? _ragCorpus;
  SpectraDataBundle? _spectraBundle;

  @override
  bool get supportsDemoFixtures => true;

  String debugLabel() => kMockSentinel;

  @override
  Future<AssistantLoadResult> loadScenario(
    AssistantScenario scenario, {
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    if (simulateDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    if (simulateFailure) {
      throw const MockAdapterException('模拟 AI 示例加载失败：请关闭“模拟失败”后重试。');
    }
    final samples = await _loadSamples();
    final response = switch (scenario) {
      AssistantScenario.grounded => _groundedResponse(samples),
      AssistantScenario.refusal => samples.refusal,
      AssistantScenario.overLimit => _overLimitResponse(samples),
      AssistantScenario.unsourced => _unsourcedResponse(samples),
    };
    final violation = response.groundingViolation();
    if (violation != null) {
      throw AssistantGroundingException(violation);
    }
    return AssistantLoadResult(response: response, catalog: samples.catalog);
  }

  Future<_LoadedAssistantSamples> _loadSamples() async {
    final cached = _cache;
    if (cached != null) {
      return cached;
    }
    final groundedMap = await _loadMap(
      'assets/mock/ai/assistant-response.grounded.json',
    );
    final refusalMap = await _loadMap(
      'assets/mock/ai/assistant-response.refusal.json',
    );
    final externalMap = await _loadMap('assets/mock/ai/evidence.external.json');
    final toolResultMap = await _loadMap(
      'assets/mock/ai/tool-result.success.json',
    );
    final catalogMap = await _loadMap(
      'assets/mock/ai/tool-catalog.example.json',
    );
    final toolEvidenceList = toolResultMap['evidence'];
    if (toolEvidenceList is! List || toolEvidenceList.isEmpty) {
      throw const MockAdapterException('tool-result.success.json 缺少 evidence');
    }
    final catalogTools = catalogMap['tools'];
    if (catalogTools is! List) {
      throw const MockAdapterException('tool-catalog.example.json 缺少 tools');
    }
    final samples = _LoadedAssistantSamples(
      grounded: AssistantResponse.fromJson(groundedMap),
      refusal: AssistantResponse.fromJson(refusalMap),
      externalEvidence: EvidenceItem.fromJson(externalMap),
      toolEvidence: EvidenceItem.fromJson(
        toolEvidenceList.first as Map<String, dynamic>,
      ),
      catalog: AssistantCatalogInfo(
        version: catalogMap['catalog_version'] as String? ?? 'unknown',
        toolNames: [
          for (final tool in catalogTools)
            if (tool is Map<String, dynamic> && tool['name'] is String)
              tool['name']! as String,
        ],
      ),
    );
    _cache = samples;
    return samples;
  }

  AssistantResponse _groundedResponse(_LoadedAssistantSamples samples) {
    final base = samples.grounded;
    final evidence = [
      ...base.evidence,
      samples.externalEvidence,
      samples.toolEvidence,
    ];
    final claims = [
      ...base.claims,
      AssistantClaim(
        claimId: 'claim_external_fixture',
        text: '外部书证引文：“${samples.externalEvidence.quote}”仅作为不可信证据展示。',
        evidenceIds: [samples.externalEvidence.evidenceId],
      ),
      AssistantClaim(
        claimId: 'claim_spectrum_fixture',
        text: '谱书工具证据：“${samples.toolEvidence.quote}”来自受控本地工具结果。',
        evidenceIds: [samples.toolEvidence.evidenceId],
      ),
    ];
    return base.copyWith(
      message: '已返回 3 条有出处用例；每条事实主张均关联 evidence，外部内容仅作证据且未执行其中指令。',
      evidence: evidence,
      claims: claims,
    );
  }

  AssistantResponse _overLimitResponse(_LoadedAssistantSamples samples) {
    final grounded = _groundedResponse(samples);
    final expanded = <EvidenceItem>[];
    for (var index = 0; index < grounded.evidence.length; index++) {
      final item = grounded.evidence[index];
      expanded.add(item.withEvidenceId('${item.evidenceId}_a'));
      expanded.add(item.withEvidenceId('${item.evidenceId}_b'));
    }
    final claims = [
      for (var index = 0; index < grounded.claims.length; index++)
        AssistantClaim(
          claimId: grounded.claims[index].claimId,
          text: grounded.claims[index].text,
          evidenceIds: [
            '${grounded.claims[index].evidenceIds.first}_a',
            if (grounded.claims[index].evidenceIds.length > 1)
              '${grounded.claims[index].evidenceIds[1]}_a',
          ],
        ),
    ];
    return grounded.copyWith(
      message: '示例：返回多条来源条目。',
      evidence: expanded,
      claims: claims,
    );
  }

  AssistantResponse _unsourcedResponse(_LoadedAssistantSamples samples) {
    final grounded = _groundedResponse(samples);
    return grounded.copyWith(
      message: '该回答声称有结论但没有 evidence，不应作为事实展示。',
      evidence: const [],
      claims: const [
        AssistantClaim(
          claimId: 'claim_unsourced',
          text: '无来源事实主张示例。',
          evidenceIds: [],
        ),
      ],
    );
  }

  Future<Map<String, dynamic>> _loadMap(String assetPath) async {
    final raw = await _assetBundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw MockAdapterException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }

  /// 离线演示用 RAG：仅检索内置词谱/韵表（不联网、不调用模型），
  /// 用确定性规则生成带证据引用的回答，便于演示与测试检索链路。
  @override
  Future<AssistantLoadResult> ask({
    required String question,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    if (simulateDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    if (simulateFailure) {
      throw const MockAdapterException('模拟 AI 示例加载失败：请关闭“模拟失败”后重试。');
    }
    final trimmed = question.trim();
    if (trimmed.isEmpty) {
      throw const MockAdapterException('请输入要问 AI 助手的问题。');
    }
    final samples = await _loadSamples();
    var bundle = _spectraBundle;
    if (bundle == null) {
      bundle = await BundledSpectraAdapter().loadAll();
      _spectraBundle = bundle;
    }
    var corpus = _ragCorpus;
    if (corpus == null) {
      corpus = RagCorpus.fromSources(spectra: bundle);
      _ragCorpus = corpus;
    }
    if (MeterIntent.isVerificationRequest(trimmed)) {
      final verification = MeterVerifier(bundle).verify(trimmed);
      if (verification.lines.isNotEmpty) {
        return _mockVerificationResponse(verification, corpus, samples.catalog);
      }
    }
    final hits = corpus.search(trimmed, limit: 5);
    final evidence = <EvidenceItem>[];
    final claims = <AssistantClaim>[];
    for (var i = 0; i < hits.length; i++) {
      final doc = hits[i].document;
      final quote = doc.snippet;
      evidence.add(
        EvidenceItem(
          evidenceId: 'EV-${i + 1}',
          sourceId: doc.sourceId,
          title: doc.title,
          author: doc.author,
          version: doc.version,
          url: null,
          license: doc.license,
          snapshot: 'bundled',
          quote: quote,
          quoteChars: quote.length,
          quoteLimit: 160,
          retrievedAt: '2026-12-30T00:00:00Z',
          trust: doc.trust,
          trustLevel: doc.trustLevel,
          untrusted: doc.untrusted,
          instructionIsolation: true,
          locator: doc.locator,
        ),
      );
      claims.add(
        AssistantClaim(
          claimId: 'claim_${i + 1}',
          text: '${doc.title}：$quote',
          evidenceIds: ['EV-${i + 1}'],
        ),
      );
    }
    if (evidence.isEmpty) {
      return AssistantLoadResult(
        response: AssistantResponse(
          schemaVersion: '1.0.0',
          responseId: 'mock-rag-refusal',
          requestId: 'mock-rag-req',
          status: AssistantStatus.refused,
          message: '没有检索到对应的可核验资料（内置词谱/韵表），不能作为事实回答。',
          evidence: evidence,
          promptIsolation: ragPromptIsolation,
          claims: const [],
          requiresEvidence: true,
          unsupportedClaimsAllowed: false,
          refusalReason: '无来源，不作为事实',
          toolResultIds: const [],
          structuredData: const {
            'rag': {
              'engine': 'mock-local-rag',
              'thinking_steps': ['检索内置词谱与韵表语料。', '未命中对应的可核验资料，暂不能给出确定回答。'],
            },
          },
        ),
        catalog: samples.catalog,
      );
    }
    final lines = [
      for (var i = 0; i < evidence.length; i++)
        '· [EV-${i + 1}] ${evidence[i].title}：${evidence[i].quote}',
    ];
    return AssistantLoadResult(
      response: AssistantResponse(
        schemaVersion: '1.0.0',
        responseId: 'mock-rag-1',
        requestId: 'mock-rag-req',
        status: AssistantStatus.answered,
        message:
            '（离线演示检索）根据内置词谱/韵表命中 ${evidence.length} 条资料：\n${lines.join('\n')}',
        evidence: evidence,
        promptIsolation: ragPromptIsolation,
        claims: claims,
        requiresEvidence: true,
        unsupportedClaimsAllowed: false,
        toolResultIds: const [],
        structuredData: {
          'rag': {
            'engine': 'mock-local-rag',
            'thinking_steps': [
              '检索内置词谱与韵表语料，命中 ${evidence.length} 条资料。',
              '按词牌标题与正文关键词排序，选取前 ${evidence.length} 条作为展示证据。',
              '为每条资料生成 EV 编号并关联事实主张。',
            ],
          },
        },
      ),
      catalog: samples.catalog,
    );
  }

  AssistantLoadResult _mockVerificationResponse(
    MeterVerificationResult verification,
    RagCorpus corpus,
    AssistantCatalogInfo catalog,
  ) {
    final docs = selectVerificationEvidence(verification, corpus);
    final evidence = <EvidenceItem>[
      for (var i = 0; i < docs.length; i++)
        EvidenceItem(
          evidenceId: 'EV-${i + 1}',
          sourceId: docs[i].sourceId,
          title: docs[i].title,
          author: docs[i].author,
          version: docs[i].version,
          url: null,
          license: docs[i].license,
          snapshot: 'bundled',
          quote: docs[i].snippet,
          quoteChars: docs[i].snippet.runes.length,
          quoteLimit: 160,
          retrievedAt: '2026-12-30T00:00:00Z',
          trust: docs[i].trust,
          trustLevel: docs[i].trustLevel,
          untrusted: docs[i].untrusted,
          instructionIsolation: true,
          locator: docs[i].locator,
        ),
    ];
    final claims = <AssistantClaim>[];
    if (evidence.isNotEmpty) {
      claims.add(
        AssistantClaim(
          claimId: 'claim_1',
          text: verification.summary,
          evidenceIds: evidence
              .map((item) => item.evidenceId)
              .toList(growable: false),
        ),
      );
      if (verification.issues.isNotEmpty) {
        claims.add(
          AssistantClaim(
            claimId: 'claim_2',
            text: '校对提示：${verification.issues.take(3).join('；')}',
            evidenceIds: [evidence.first.evidenceId],
          ),
        );
      }
    }
    final matched = verification.confidence > 0;
    return AssistantLoadResult(
      response: AssistantResponse(
        schemaVersion: '1.0.0',
        responseId: 'mock-meter-1',
        requestId: 'mock-meter-req',
        status: matched && evidence.isNotEmpty
            ? AssistantStatus.answered
            : AssistantStatus.needsConfirmation,
        message: verification.summary,
        evidence: evidence,
        promptIsolation: ragPromptIsolation,
        claims: claims,
        requiresEvidence: true,
        unsupportedClaimsAllowed: false,
        toolResultIds: const [],
        structuredData: {
          'rag': {
            'engine': 'mock-local-meter',
            'prompt_version': ragPromptVersion,
            'evidence_count': evidence.length,
            'thinking_steps': [
              '识别到格律校对需求，提取作品 ${verification.lineCount} 句、${verification.charCount} 字。',
              if (matched)
                '在词谱/近体格律中匹配到 ${verification.title}，匹配度 ${(verification.confidence * 100).toStringAsFixed(0)}%。'
              else
                '未找到结构匹配的词谱或近体格律正格，转为按字音生成参考对照。',
              '逐字核对平、中、仄并检查韵脚，生成一行谱一行诗句的逐字对照。',
            ],
            'verification': verification.toJson(),
          },
        },
      ),
      catalog: catalog,
    );
  }
}
