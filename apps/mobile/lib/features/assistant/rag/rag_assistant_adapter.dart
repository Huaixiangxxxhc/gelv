import 'dart:async';
import 'dart:convert';

import '../../../core/adapter_exceptions.dart';
import '../../../core/adapters.dart';
import '../../../core/app_config.dart';
import '../../../core/remote_reference_adapter.dart';
import '../../../data/bundled_spectra_adapter.dart';
import '../../reference/reference_models.dart';
import '../../spectra/spectra_models.dart';
import '../../settings/api_key_store.dart';
import '../../settings/ai_provider_config_store.dart';
import '../assistant_models.dart';
import 'llm_client.dart';
import 'meter_verifier.dart';
import 'rag_corpus.dart';
import 'rag_models.dart';
import 'rag_prompts.dart';

/// 基于 RAG 的 AI 助手适配器（生产模式）：
///  1. 语料 = 内置词谱/韵表 + 在线拉取的诗词库/词典/典故；
///  2. 对用户问题做本地检索（中文字符 n-gram），按相关性装配参考资料；
///  3. 通过 BYOK（系统安全存储中的 API Key）调用 OpenAI 兼容模型，
///     以 Prompt v5 约束模型只引用资料并输出结构化 claims；
///  4. 后端校验每条 claim 的证据编号；无引用/无资料时拒答（无来源，不作为事实）。
class RagAssistantAdapter implements AssistantAdapter {
  RagAssistantAdapter({
    required this.keyStore,
    SpectraAdapter? spectraLoader,
    ReferenceAdapter? referenceLoader,
    LlmClient Function(String apiKey)? llmClientFactory,
    AiProviderConfigStore? providerConfigStore,
    String? aiBaseUrl,
    String? aiModel,
    RagCorpus? corpusOverride,
    SpectraDataBundle? spectraOverride,
    DateTime Function()? clock,
  }) : _spectraLoader = spectraLoader ?? BundledSpectraAdapter(),
       _referenceLoader = referenceLoader ?? RemoteReferenceAdapter(),
       _llmClientFactory = llmClientFactory,
       _providerConfigStore = providerConfigStore,
       _aiBaseUrl = aiBaseUrl ?? AppConfig.aiBaseUrl,
       _aiModel = aiModel ?? AppConfig.aiModel,
       _corpusOverride = corpusOverride,
       _spectraOverride = spectraOverride,
       _clock = clock ?? DateTime.now;

  final ApiKeyStore keyStore;
  final SpectraAdapter _spectraLoader;
  final ReferenceAdapter _referenceLoader;
  final LlmClient Function(String apiKey)? _llmClientFactory;
  final AiProviderConfigStore? _providerConfigStore;
  final String _aiBaseUrl;
  final String _aiModel;
  final RagCorpus? _corpusOverride;
  final SpectraDataBundle? _spectraOverride;
  final DateTime Function() _clock;

  RagCorpus? _corpus;
  RagCorpus? _bundledCorpus;
  Future<RagCorpus>? _loadingCorpus;
  SpectraDataBundle? _spectraBundle;
  bool _onlineRefreshInFlight = false;
  String? _onlineError;
  int _counter = 0;

  @override
  bool get supportsDemoFixtures => false;

  String debugLabel() => 'rag_assistant_v1';

  @override
  Future<AssistantLoadResult> loadScenario(
    AssistantScenario scenario, {
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) {
    final question = switch (scenario) {
      AssistantScenario.grounded => '请介绍《忆江南》正体的句数、字数、句式与韵脚，并说明平水韵里“看”字所属韵部。',
      AssistantScenario.refusal => '请引经据典说明完全不存在的词牌《彩虹仙子》的格律与出处。',
      AssistantScenario.overLimit => '请说明《忆江南》正体的句式特点。',
      AssistantScenario.unsourced => '请给出《彩虹仙子》的作者与出处。',
    };
    return ask(
      question: question,
      simulateDelay: simulateDelay,
      simulateFailure: simulateFailure,
    );
  }

  @override
  Future<AssistantLoadResult> ask({
    required String question,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    if (simulateDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (simulateFailure) {
      throw const AdapterException(
        '模拟 AI 请求失败：请关闭“模拟失败”后重试。',
        code: 'AI_SIMULATED_FAILURE',
      );
    }
    final trimmed = question.trim();
    if (trimmed.isEmpty) {
      throw const AdapterException('请输入要问 AI 助手的问题。', code: 'EMPTY_QUESTION');
    }
    if (MeterIntent.isVerificationRequest(trimmed)) {
      final bundle = await _ensureSpectra();
      final verification = MeterVerifier(bundle).verify(trimmed);
      if (verification.lines.isNotEmpty) {
        // 本地格律校对只需要内置词谱/韵表，不能因在线资料慢加载阻塞。
        final corpus =
            _corpusOverride ??
            _bundledCorpus ??
            (_bundledCorpus = RagCorpus.fromSources(spectra: bundle));
        return _wrap(_verificationResponse(verification, corpus));
      }
    }
    final corpus = await _ensureCorpus();
    final hits = corpus.search(trimmed, limit: 32);
    if (hits.isEmpty) {
      return _wrap(_refusal('没有检索到可核验的参考资料（内置词谱/韵表或在线资料），不能作为事实回答。', corpus));
    }
    // 引用条数不设固定上下限：按问题与证据长度动态装配候选，由模型按需引用。
    // 仅在总字符预算耗尽时停止加入候选，避免长资料挤占上下文。
    const int referenceCharBudget = 6400;
    const int maxDocChars = 420;
    final references = <RagReference>[];
    var evidenceChars = 0;
    for (final hit in hits) {
      final doc = hit.document;
      final docChars = doc.text.runes.length > maxDocChars
          ? maxDocChars
          : doc.text.runes.length;
      if (references.isNotEmpty &&
          evidenceChars + docChars > referenceCharBudget) {
        break;
      }
      references.add(RagReference('E${references.length + 1}', doc));
      evidenceChars += docChars;
    }
    if (references.isEmpty) {
      return _wrap(_refusal('没有检索到可核验的参考资料，不能作为事实回答。', corpus));
    }
    final userPrompt = buildRagUserPrompt(
      question: trimmed,
      references: references,
    );
    final providerConfig = await _providerConfigStore?.load();
    String baseUrl;
    if (_providerConfigStore != null) {
      final savedBaseUrl = providerConfig?.baseUrl.trim() ?? '';
      final envBaseUrl = AppConfig.aiBaseUrlOverride.trim();
      if (savedBaseUrl.isEmpty && envBaseUrl.isEmpty) {
        throw const AdapterException(
          '尚未配置模型服务商 API Base URL。请前往“设置 → 模型服务配置”，'
          '选择或填写 OpenAI 兼容服务商（如基元律动、DeepSeek）的 Base URL 与模型名后重试。',
          code: 'AI_PROVIDER_NOT_CONFIGURED',
        );
      }
      baseUrl = savedBaseUrl.isNotEmpty ? savedBaseUrl : envBaseUrl;
    } else {
      baseUrl = _aiBaseUrl;
    }
    final model = (providerConfig?.model.trim().isNotEmpty ?? false)
        ? providerConfig!.model.trim()
        : _aiModel;
    String raw;
    try {
      raw = await keyStore.withSecretForRequest((secret) async {
        final client = _llmClientFactory != null
            ? _llmClientFactory(secret)
            : OpenAiCompatibleClient(
                apiKey: secret,
                baseUrl: baseUrl,
                model: model,
              );
        return client.complete(
          systemPrompt: ragSystemPromptV5,
          userPrompt: userPrompt,
        );
      });
    } on StateError catch (error) {
      throw AdapterException(error.message, code: 'NO_API_KEY');
    } on AdapterException {
      rethrow;
    } catch (error) {
      throw AdapterException('AI 请求失败：$error', code: 'AI_REQUEST_FAILED');
    }
    return _wrap(_groundFromModel(raw, references, corpus));
  }

  Future<RagCorpus> _ensureCorpus() async {
    final override = _corpusOverride;
    if (override != null) {
      return override;
    }
    final cached = _corpus;
    if (cached != null) {
      if (!cached.hasOnlineDocuments &&
          _onlineError != null &&
          !_onlineRefreshInFlight) {
        _refreshOnlineInBackground();
      }
      return cached;
    }
    final loading = _loadingCorpus;
    if (loading != null) {
      return loading;
    }
    final future = _loadCorpus();
    _loadingCorpus = future;
    return future.whenComplete(() {
      if (identical(_loadingCorpus, future)) {
        _loadingCorpus = null;
      }
    });
  }

  Future<RagCorpus> _loadCorpus() async {
    final spectraFuture = _ensureSpectra();
    final referenceFuture = _fetchOnlineReference();
    final spectra = await spectraFuture;
    final bundled = _bundledCorpus ??= RagCorpus.fromSources(spectra: spectra);
    // 在线包体积约 7.2 MB，慢网下可达数十秒；等待 1.5 秒后先用内置语料
    // 回答，同时后台拉取并在完成后替换缓存，下一问自动使用完整在线语料。
    final quick = await Future.any<Object?>([
      referenceFuture,
      Future<Object?>.delayed(const Duration(milliseconds: 1500), () => null),
    ]);
    if (quick is _ReferenceLoadResult) {
      return _applyReferenceResult(spectra, bundled, quick);
    }
    _corpus = bundled;
    _onlineRefreshInFlight = true;
    unawaited(
      referenceFuture
          .then((result) {
            _applyReferenceResult(spectra, bundled, result);
          })
          .whenComplete(() {
            _onlineRefreshInFlight = false;
          }),
    );
    return bundled;
  }

  Future<_ReferenceLoadResult> _fetchOnlineReference() async {
    try {
      final reference = await _referenceLoader.loadAll();
      return _ReferenceLoadResult(reference, null);
    } on AdapterException catch (error) {
      return _ReferenceLoadResult(null, error.message);
    } catch (error) {
      return _ReferenceLoadResult(null, error.toString());
    }
  }

  RagCorpus _applyReferenceResult(
    SpectraDataBundle spectra,
    RagCorpus bundled,
    _ReferenceLoadResult result,
  ) {
    final reference = result.reference;
    if (reference == null) {
      _onlineError = result.error;
      _corpus = bundled;
      return bundled;
    }
    _onlineError = null;
    final corpus = RagCorpus.fromSources(
      spectra: spectra,
      reference: reference,
    );
    _corpus = corpus;
    return corpus;
  }

  void _refreshOnlineInBackground() {
    if (_onlineRefreshInFlight) {
      return;
    }
    _onlineRefreshInFlight = true;
    // 立即发起请求，保证在线失败后的下一次提问确实产生重试调用。
    final referenceFuture = _fetchOnlineReference();
    unawaited(
      () async {
        final spectra = await _ensureSpectra();
        final bundled =
            _bundledCorpus ?? RagCorpus.fromSources(spectra: spectra);
        final result = await referenceFuture;
        _applyReferenceResult(spectra, bundled, result);
      }().whenComplete(() {
        _onlineRefreshInFlight = false;
      }),
    );
  }

  Future<SpectraDataBundle> _ensureSpectra() async {
    final override = _spectraOverride;
    if (override != null) {
      return override;
    }
    final cached = _spectraBundle;
    if (cached != null) {
      return cached;
    }
    final bundle = await _spectraLoader.loadAll();
    _spectraBundle = bundle;
    return bundle;
  }

  AssistantResponse _verificationResponse(
    MeterVerificationResult verification,
    RagCorpus corpus,
  ) {
    final docs = selectVerificationEvidence(verification, corpus);
    final evidence = <EvidenceItem>[
      for (var i = 0; i < docs.length; i++)
        _evidenceItem('EV-${i + 1}', docs[i]),
    ];
    final claims = <AssistantClaim>[];
    if (evidence.isNotEmpty) {
      final summaryEvidence = evidence
          .map((item) => item.evidenceId)
          .toList(growable: false);
      claims.add(
        AssistantClaim(
          claimId: 'claim_1',
          text: verification.summary,
          evidenceIds: summaryEvidence,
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
    final steps = [
      '识别到格律校对需求，提取作品 ${verification.lineCount} 句、${verification.charCount} 字。',
      if (matched)
        '在词谱/近体格律中匹配到 ${verification.title}，匹配度 ${(verification.confidence * 100).toStringAsFixed(0)}%。'
      else
        '未找到结构完全匹配的已知词谱或近体格律正格，转为按字音生成参考平仄对照。',
      '逐字核对平、中、仄，并按平水韵检查韵脚，发现 ${verification.issues.length} 处提示。',
      '生成一行谱、一行诗句的逐字对照并完成证据引用校验。',
    ];
    final status = matched && evidence.isNotEmpty
        ? AssistantStatus.answered
        : AssistantStatus.needsConfirmation;
    final confidenceLabel = !matched
        ? 'low'
        : verification.confidence >= 0.8
        ? 'high'
        : verification.confidence >= 0.55
        ? 'medium'
        : 'low';
    return AssistantResponse(
      schemaVersion: '1.0.0',
      responseId: _nextId('resp'),
      requestId: _nextId('req'),
      status: status,
      message: verification.summary,
      evidence: evidence,
      promptIsolation: ragPromptIsolation,
      claims: claims,
      requiresEvidence: true,
      unsupportedClaimsAllowed: false,
      toolResultIds: const [],
      structuredData: {
        'rag': {
          'engine': 'local-meter-v1',
          'prompt_version': ragPromptVersion,
          'corpus_documents': corpus.documents.length,
          'references': docs.length,
          'evidence_count': evidence.length,
          'confidence': confidenceLabel,
          'thinking_steps': steps,
          'online_available': _onlineAvailable(corpus),
          'verification': verification.toJson(),
          if (_onlineError != null) 'online_error': _onlineError,
        },
      },
    );
  }

  AssistantResponse _groundFromModel(
    String raw,
    List<RagReference> references,
    RagCorpus corpus,
  ) {
    final payload = _decodeModelJson(raw);
    if (payload == null) {
      return _refusal(
        'AI 返回内容格式异常，请稍后重试。',
        corpus,
        thinkingSteps: _fallbackRefusalThinking(references),
      );
    }
    final modelThinking = _parseThinkingSteps(payload['thinking_steps']);
    final answer = payload['answer'] is String
        ? (payload['answer'] as String).trim()
        : '';
    final rawConfidence = payload['confidence'];
    final confidence =
        rawConfidence is String &&
            const {'high', 'medium', 'low'}.contains(rawConfidence.trim())
        ? rawConfidence.trim()
        : 'medium';
    final labelToEv = <String, String>{
      for (var i = 0; i < references.length; i++)
        references[i].label: 'EV-${i + 1}',
    };
    final evToRef = <String, RagReference>{
      for (var i = 0; i < references.length; i++) 'EV-${i + 1}': references[i],
    };
    final claims = <AssistantClaim>[];
    final cited = <String>{};
    final rawClaims = payload['claims'];
    if (rawClaims is List) {
      for (final item in rawClaims) {
        if (item is! Map<String, dynamic>) {
          continue;
        }
        final text = item['text'] is String
            ? (item['text'] as String).trim()
            : '';
        final rawIds = item['evidence_ids'];
        if (text.isEmpty || rawIds is! List) {
          continue;
        }
        final mapped = <String>[];
        var valid = true;
        for (final id in rawIds) {
          final label = id is String ? _normalizeEvidenceLabel(id) : null;
          final ev = label == null ? null : labelToEv[label];
          if (ev == null) {
            valid = false;
            break;
          }
          if (!mapped.contains(ev)) {
            mapped.add(ev);
          }
        }
        if (!valid || mapped.isEmpty) {
          continue;
        }
        claims.add(
          AssistantClaim(
            claimId: 'claim_${claims.length + 1}',
            text: text,
            evidenceIds: mapped,
          ),
        );
        cited.addAll(mapped);
      }
    }
    if (answer.isEmpty && rawClaims is List && rawClaims.isEmpty) {
      return _refusal(
        '依据当前可核验资料，暂时无法确认这个问题。请补充更具体的词牌、作品或韵部信息后再试。',
        corpus,
        thinkingSteps: modelThinking.isNotEmpty
            ? modelThinking
            : _fallbackRefusalThinking(references),
      );
    }
    if (answer.isEmpty || claims.isEmpty) {
      return _refusal(
        '这次回答未能提供可核验引用，请补充更具体的作品、词牌或韵部后再试。',
        corpus,
        thinkingSteps: modelThinking.isNotEmpty
            ? modelThinking
            : _fallbackRefusalThinking(references),
      );
    }
    final invalidAnswerMarkers = RegExp(r'[\[【]\s*(E\d+)\s*[\]】]')
        .allMatches(answer)
        .map((match) => match.group(1)!)
        .where((label) => !labelToEv.containsKey(label))
        .toSet();
    if (invalidAnswerMarkers.isNotEmpty) {
      return _refusal(
        '这次回答引用了未提供的资料编号，已拦截；请重新提问后再试。',
        corpus,
        thinkingSteps: modelThinking.isNotEmpty
            ? modelThinking
            : _fallbackRefusalThinking(references),
      );
    }
    final validCitationMarkers = RegExp(r'[\[【]\s*(E\d+)\s*[\]】]')
        .allMatches(answer)
        .map((match) => match.group(1)!)
        .where(labelToEv.containsKey)
        .toSet();
    if (validCitationMarkers.isEmpty) {
      return _refusal(
        '这次回答没有标注可核验的资料依据，已拦截；请重新提问后再试。',
        corpus,
        thinkingSteps: modelThinking.isNotEmpty
            ? modelThinking
            : _fallbackRefusalThinking(references),
      );
    }
    final evidence = <EvidenceItem>[];
    for (var i = 0; i < references.length; i++) {
      final evId = 'EV-${i + 1}';
      if (cited.contains(evId)) {
        final ref = evToRef[evId]!;
        evidence.add(_evidenceItem(evId, ref.document));
      }
    }
    final structured = _ragStructured(
      references: references,
      evidenceCount: evidence.length,
      confidence: confidence,
      corpus: corpus,
      thinkingSteps: modelThinking.isNotEmpty
          ? modelThinking
          : _fallbackAnswerThinking(references, evidence),
    );
    return AssistantResponse(
      schemaVersion: '1.0.0',
      responseId: _nextId('resp'),
      requestId: _nextId('req'),
      status: AssistantStatus.answered,
      message: answer,
      evidence: evidence,
      promptIsolation: ragPromptIsolation,
      claims: claims,
      requiresEvidence: true,
      unsupportedClaimsAllowed: false,
      toolResultIds: const [],
      structuredData: structured,
    );
  }

  AssistantResponse _refusal(
    String message,
    RagCorpus corpus, {
    List<EvidenceItem> partialEvidence = const [],
    List<String>? thinkingSteps,
  }) {
    final steps =
        thinkingSteps ??
        [
          '检索内置词谱/韵表与在线资料，筛选与问题相关的条目。',
          partialEvidence.isEmpty
              ? '未找到足够的可核验资料，按无来源规则拒答。'
              : '检索到 ${partialEvidence.length} 条参考资料，但暂未形成可核验的确定回答。',
        ];
    return AssistantResponse(
      schemaVersion: '1.0.0',
      responseId: _nextId('resp'),
      requestId: _nextId('req'),
      status: AssistantStatus.refused,
      message: message,
      evidence: partialEvidence,
      promptIsolation: ragPromptIsolation,
      claims: const [],
      requiresEvidence: true,
      unsupportedClaimsAllowed: false,
      refusalReason: message,
      toolResultIds: const [],
      structuredData: {
        'rag': {
          'engine': 'rag-v1',
          'prompt_version': ragPromptVersion,
          'corpus_documents': corpus.documents.length,
          'evidence_count': partialEvidence.length,
          'thinking_steps': steps,
          'online_available': _onlineAvailable(corpus),
          if (_onlineError != null) 'online_error': _onlineError,
        },
      },
    );
  }

  Map<String, dynamic> _ragStructured({
    required List<RagReference> references,
    required int evidenceCount,
    required String confidence,
    required RagCorpus corpus,
    required List<String> thinkingSteps,
  }) {
    final kinds = <String, int>{};
    for (final ref in references) {
      kinds[ref.document.kind] = (kinds[ref.document.kind] ?? 0) + 1;
    }
    return {
      'rag': {
        'engine': 'rag-v1',
        'prompt_version': ragPromptVersion,
        'corpus_documents': corpus.documents.length,
        'references': references.length,
        'evidence_count': evidenceCount,
        'confidence': confidence,
        'thinking_steps': thinkingSteps,
        'kinds': kinds,
        'online_available': _onlineAvailable(corpus),
        if (_onlineError != null) 'online_error': _onlineError,
      },
    };
  }

  bool _onlineAvailable(RagCorpus corpus) =>
      _onlineError == null && corpus.hasOnlineDocuments;

  List<String> _parseThinkingSteps(Object? raw) {
    if (raw is! List) {
      return const [];
    }
    final steps = <String>[];
    for (final item in raw) {
      if (item is! String) {
        continue;
      }
      final cleaned = item.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isEmpty) {
        continue;
      }
      steps.add(_truncateRunes(cleaned, 220));
      if (steps.length >= 6) {
        break;
      }
    }
    return steps;
  }

  List<String> _fallbackAnswerThinking(
    List<RagReference> references,
    List<EvidenceItem> evidence,
  ) {
    final kinds = <String, int>{};
    for (final ref in references) {
      kinds[ref.document.kind] = (kinds[ref.document.kind] ?? 0) + 1;
    }
    final kindSummary = kinds.entries
        .map((entry) => '${entry.key} ${entry.value}')
        .join('、');
    return [
      '检索并筛选 ${references.length} 条参考资料（$kindSummary）。',
      '核对 ${evidence.length} 条被引用证据的来源、版本与可信标记。',
      '完成事实主张到证据编号的映射，并核对引用编号与主张的一致性。',
    ];
  }

  List<String> _fallbackRefusalThinking(List<RagReference> references) {
    return [
      '检索并筛选 ${references.length} 条候选参考资料。',
      '可用资料不足，或模型输出未通过证据引用校验。',
      '按无来源规则拒答，不输出未经支持的事实主张。',
    ];
  }

  String _truncateRunes(String value, int maxRunes) {
    final runes = value.runes.toList(growable: false);
    if (runes.length <= maxRunes) {
      return value;
    }
    return '${String.fromCharCodes(runes.take(maxRunes))}…';
  }

  EvidenceItem _evidenceItem(String evId, RagDocument doc) {
    const quoteLimit = 160;
    final quote = doc.snippet;
    return EvidenceItem(
      evidenceId: evId,
      sourceId: doc.sourceId,
      title: doc.title,
      author: doc.author,
      version: doc.version,
      url: null,
      license: doc.license,
      snapshot: doc.isBundled ? 'bundled' : 'remote',
      quote: quote,
      quoteChars: quote.runes.length,
      quoteLimit: quoteLimit,
      retrievedAt: _clock().toUtc().toIso8601String(),
      trust: doc.trust,
      trustLevel: doc.trustLevel,
      untrusted: doc.untrusted,
      instructionIsolation: true,
      locator: doc.locator,
    );
  }

  Map<String, dynamic>? _decodeModelJson(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      final lines = cleaned.split('\n');
      if (lines.isNotEmpty && lines.first.trimLeft().startsWith('```')) {
        lines.removeAt(0);
      }
      if (lines.isNotEmpty && lines.last.trim().startsWith('```')) {
        lines.removeLast();
      }
      cleaned = lines.join('\n').trim();
    }
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return null;
    }
    try {
      final decoded = jsonDecode(cleaned.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  String _nextId(String prefix) {
    _counter++;
    return '$prefix-rag-$_counter';
  }

  String? _normalizeEvidenceLabel(String raw) {
    var value = raw.trim();
    if ((value.startsWith('[') && value.endsWith(']')) ||
        (value.startsWith('【') && value.endsWith('】'))) {
      value = value.substring(1, value.length - 1).trim();
    }
    final upper = value.toUpperCase();
    return RegExp(r'^E[1-9][0-9]*$').hasMatch(upper) ? upper : null;
  }

  AssistantLoadResult _wrap(AssistantResponse response) {
    return AssistantLoadResult(
      response: response,
      catalog: const AssistantCatalogInfo(
        version: ragPromptVersion,
        toolNames: [
          'validate',
          'rag_retrieve',
          'spectra',
          'rhyme',
          'lexicon',
          'allusion',
        ],
      ),
    );
  }
}

class _ReferenceLoadResult {
  const _ReferenceLoadResult(this.reference, this.error);

  final ReferenceIndexData? reference;
  final String? error;
}
