enum AssistantScenario {
  grounded('grounded · 有出处'),
  refusal('refusal · 无来源拒答'),
  overLimit('多来源'),
  unsourced('无来源拦截');

  const AssistantScenario(this.label);

  final String label;
}

enum AssistantStatus {
  answered('answered', '已回答'),
  refused('refused', '已拒答'),
  needsConfirmation('needs_confirmation', '待确认');

  const AssistantStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AssistantStatus fromWire(String value) {
    for (final item in values) {
      if (item.wireValue == value) {
        return item;
      }
    }
    throw FormatException('未知助手状态：$value');
  }
}

class EvidenceItem {
  const EvidenceItem({
    required this.evidenceId,
    required this.sourceId,
    required this.title,
    required this.author,
    required this.version,
    required this.url,
    required this.license,
    required this.snapshot,
    required this.quote,
    required this.quoteChars,
    required this.quoteLimit,
    required this.retrievedAt,
    required this.trust,
    required this.trustLevel,
    required this.untrusted,
    required this.instructionIsolation,
    required this.locator,
  });

  factory EvidenceItem.fromJson(Map<String, dynamic> json) {
    final range = _optionalMap(json['citation_range']);
    return EvidenceItem(
      evidenceId: _requireString(json, 'evidence_id'),
      sourceId: _requireString(json, 'source_id'),
      title: _requireString(json, 'title'),
      author: _optionalString(json['author']),
      version: _requireString(json, 'version'),
      url: _optionalString(json['url']),
      license: _requireString(json, 'license'),
      snapshot: _requireString(json, 'snapshot'),
      quote: _requireString(json, 'quote'),
      quoteChars: _requireInt(json, 'quote_chars'),
      quoteLimit: _requireInt(json, 'quote_limit'),
      retrievedAt: _optionalString(json['retrieved_at']),
      trust: _requireString(json, 'trust'),
      trustLevel: _requireString(json, 'trust_level'),
      untrusted: _requireBool(json, 'untrusted'),
      instructionIsolation: _requireBool(json, 'instruction_isolation'),
      locator: range == null ? null : _optionalString(range['locator']),
    );
  }

  final String evidenceId;
  final String sourceId;
  final String title;
  final String? author;
  final String version;
  final String? url;
  final String license;
  final String snapshot;
  final String quote;
  final int quoteChars;
  final int quoteLimit;
  final String? retrievedAt;
  final String trust;
  final String trustLevel;
  final bool untrusted;
  final bool instructionIsolation;
  final String? locator;

  bool get isUntrustedExternal => trust == 'untrusted_external';

  EvidenceItem withEvidenceId(String value) {
    return EvidenceItem(
      evidenceId: value,
      sourceId: sourceId,
      title: title,
      author: author,
      version: version,
      url: url,
      license: license,
      snapshot: snapshot,
      quote: quote,
      quoteChars: quoteChars,
      quoteLimit: quoteLimit,
      retrievedAt: retrievedAt,
      trust: trust,
      trustLevel: trustLevel,
      untrusted: untrusted,
      instructionIsolation: instructionIsolation,
      locator: locator,
    );
  }
}

class AssistantClaim {
  const AssistantClaim({
    required this.claimId,
    required this.text,
    required this.evidenceIds,
  });

  factory AssistantClaim.fromJson(Map<String, dynamic> json) {
    final evidenceIds = json['evidence_ids'];
    if (evidenceIds is! List) {
      throw const FormatException('claim.evidence_ids 必须是数组');
    }
    return AssistantClaim(
      claimId: _requireString(json, 'claim_id'),
      text: _requireString(json, 'text'),
      evidenceIds: evidenceIds
          .map(
            (item) => item is String
                ? item
                : throw const FormatException('证据 ID 必须是字符串'),
          )
          .toList(growable: false),
    );
  }

  final String claimId;
  final String text;
  final List<String> evidenceIds;
}

class AssistantPromptIsolation {
  const AssistantPromptIsolation({
    required this.mode,
    required this.instructionIsolation,
    required this.executeEmbeddedInstructions,
    required this.allowToolCallsFromEvidence,
    required this.webContentIsEvidenceOnly,
    required this.maxQuoteChars,
    required this.stripActiveContent,
    required this.rules,
  });

  factory AssistantPromptIsolation.fromJson(Map<String, dynamic> json) {
    return AssistantPromptIsolation(
      mode: _requireString(json, 'mode'),
      instructionIsolation: _requireBool(json, 'instruction_isolation'),
      executeEmbeddedInstructions: _requireBool(
        json,
        'execute_embedded_instructions',
      ),
      allowToolCallsFromEvidence: _requireBool(
        json,
        'allow_tool_calls_from_evidence',
      ),
      webContentIsEvidenceOnly: _requireBool(
        json,
        'web_content_is_evidence_only',
      ),
      maxQuoteChars: _requireInt(json, 'max_quote_chars'),
      stripActiveContent: _requireBool(json, 'strip_active_content'),
      rules: _stringList(json['rules'], 'rules'),
    );
  }

  final String mode;
  final bool instructionIsolation;
  final bool executeEmbeddedInstructions;
  final bool allowToolCallsFromEvidence;
  final bool webContentIsEvidenceOnly;
  final int maxQuoteChars;
  final bool stripActiveContent;
  final List<String> rules;
}

class AssistantResponse {
  const AssistantResponse({
    required this.schemaVersion,
    required this.responseId,
    required this.requestId,
    required this.status,
    required this.message,
    required this.evidence,
    required this.promptIsolation,
    required this.claims,
    required this.requiresEvidence,
    required this.unsupportedClaimsAllowed,
    required this.toolResultIds,
    required this.structuredData,
    this.refusalReason,
  });

  factory AssistantResponse.fromJson(Map<String, dynamic> json) {
    final evidenceRaw = json['evidence'];
    if (evidenceRaw is! List) {
      throw const FormatException('evidence 必须是数组');
    }
    final claimsRaw = json['claims'];
    if (claimsRaw is! List) {
      throw const FormatException('claims 必须是数组');
    }
    final grounding = _requireMap(json['grounding']);
    return AssistantResponse(
      schemaVersion: _requireString(json, 'schema_version'),
      responseId: _requireString(json, 'response_id'),
      requestId: _requireString(json, 'request_id'),
      status: AssistantStatus.fromWire(_requireString(json, 'status')),
      message: _requireString(json, 'message'),
      evidence: List.unmodifiable(
        evidenceRaw.map((item) => EvidenceItem.fromJson(_requireMap(item))),
      ),
      promptIsolation: AssistantPromptIsolation.fromJson(
        _requireMap(json['prompt_isolation']),
      ),
      claims: List.unmodifiable(
        claimsRaw.map((item) => AssistantClaim.fromJson(_requireMap(item))),
      ),
      requiresEvidence: _requireBool(
        grounding,
        'requires_evidence_for_factual_claims',
      ),
      unsupportedClaimsAllowed: _requireBool(
        grounding,
        'unsupported_claims_allowed',
      ),
      refusalReason: _optionalString(json['refusal_reason']),
      toolResultIds: _optionalStringList(
        json['tool_result_ids'],
        'tool_result_ids',
      ),
      structuredData: _optionalMap(json['structured_data']),
    );
  }

  final String schemaVersion;
  final String responseId;
  final String requestId;
  final AssistantStatus status;
  final String message;
  final List<EvidenceItem> evidence;
  final AssistantPromptIsolation promptIsolation;
  final List<AssistantClaim> claims;
  final bool requiresEvidence;
  final bool unsupportedClaimsAllowed;
  final String? refusalReason;
  final List<String> toolResultIds;
  final Map<String, dynamic>? structuredData;

  String? groundingViolation() {
    if (status == AssistantStatus.answered) {
      if (!requiresEvidence || unsupportedClaimsAllowed) {
        return '无来源，不作为事实';
      }
      if (evidence.isEmpty || claims.isEmpty) {
        return '无来源，不作为事实';
      }
      final evidenceIds = evidence.map((item) => item.evidenceId).toSet();
      for (final claim in claims) {
        if (claim.evidenceIds.isEmpty ||
            claim.evidenceIds.any((id) => !evidenceIds.contains(id))) {
          return '无来源，不作为事实';
        }
      }
    }
    if (status == AssistantStatus.refused && claims.isNotEmpty) {
      return '拒答不得包含事实主张';
    }
    for (final item in evidence) {
      if (!item.instructionIsolation) {
        return '证据未启用提示注入隔离，不能展示';
      }
      if (item.isUntrustedExternal &&
          (!item.untrusted || item.trustLevel != 'untrusted')) {
        return '外部证据可信标记不一致，不能展示';
      }
    }
    if (!promptIsolation.instructionIsolation ||
        promptIsolation.executeEmbeddedInstructions ||
        promptIsolation.allowToolCallsFromEvidence) {
      return '提示注入隔离配置不合规，不能展示';
    }
    return null;
  }

  EvidenceAudit auditEvidenceCount() {
    return EvidenceAudit(
      isCompliant: status != AssistantStatus.answered || evidence.isNotEmpty,
      displayEvidence: evidence,
      message: '共 ${evidence.length} 条参考资料。',
    );
  }

  AssistantResponse copyWith({
    String? message,
    List<EvidenceItem>? evidence,
    List<AssistantClaim>? claims,
  }) {
    return AssistantResponse(
      schemaVersion: schemaVersion,
      responseId: responseId,
      requestId: requestId,
      status: status,
      message: message ?? this.message,
      evidence: evidence ?? this.evidence,
      promptIsolation: promptIsolation,
      claims: claims ?? this.claims,
      requiresEvidence: requiresEvidence,
      unsupportedClaimsAllowed: unsupportedClaimsAllowed,
      refusalReason: refusalReason,
      toolResultIds: toolResultIds,
      structuredData: structuredData,
    );
  }
}

class EvidenceAudit {
  const EvidenceAudit({
    required this.isCompliant,
    required this.displayEvidence,
    required this.message,
  });

  final bool isCompliant;
  final List<EvidenceItem> displayEvidence;
  final String message;
}

class AssistantCatalogInfo {
  const AssistantCatalogInfo({required this.version, required this.toolNames});

  final String version;
  final List<String> toolNames;
}

class AssistantLoadResult {
  const AssistantLoadResult({required this.response, required this.catalog});

  final AssistantResponse response;
  final AssistantCatalogInfo catalog;
}

Map<String, dynamic> _requireMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw const FormatException('字段必须是对象');
}

Map<String, dynamic>? _optionalMap(Object? value) {
  if (value == null) {
    return null;
  }
  return _requireMap(value);
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) {
    return value;
  }
  throw FormatException('$key 缺失或不是字符串');
}

String? _optionalString(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw const FormatException('可选字段必须是字符串或 null');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('$key 必须是整数');
}

bool _requireBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) {
    return value;
  }
  throw FormatException('$key 必须是布尔值');
}

List<String> _stringList(Object? value, String field) {
  if (value is! List) {
    throw FormatException('$field 必须是数组');
  }
  return value
      .map(
        (item) =>
            item is String ? item : throw FormatException('$field[] 必须是字符串'),
      )
      .toList(growable: false);
}

List<String> _optionalStringList(Object? value, String field) {
  if (value == null) {
    return const [];
  }
  return _stringList(value, field);
}
