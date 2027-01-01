import 'dart:convert';

import 'package:flutter/services.dart';

class GenreSpec {
  const GenreSpec({
    required this.id,
    required this.support,
    required this.label,
    required this.scope,
    required this.experimental,
    required this.ui,
    this.note,
  });

  factory GenreSpec.fromJson(String id, Map<String, dynamic> json) {
    return GenreSpec(
      id: id,
      support: _requireString(json, 'support'),
      label: _requireString(json, 'label'),
      scope: _requireString(json, 'scope'),
      experimental: _requireBool(json, 'experimental'),
      ui: _requireString(json, 'ui'),
      note: _optionalString(json['note']),
    );
  }

  final String id;
  final String support;
  final String label;
  final String scope;
  final bool experimental;
  final String ui;
  final String? note;

  bool get isUnsupported => support == 'unsupported';
  bool get isDisabled => isUnsupported || ui.contains('disabled');
  bool get showsExperimentalBadge =>
      experimental || ui == 'show_with_experimental_badge';
}

class FeatureSpec {
  const FeatureSpec({
    required this.id,
    required this.support,
    required this.label,
    required this.experimental,
    required this.ui,
    this.scope = '',
  });

  factory FeatureSpec.fromJson(String id, Map<String, dynamic> json) {
    return FeatureSpec(
      id: id,
      support: _requireString(json, 'support'),
      label: _requireString(json, 'label'),
      experimental: _requireBool(json, 'experimental'),
      ui: _requireString(json, 'ui'),
      scope: _optionalString(json['scope']) ?? '',
    );
  }

  final String id;
  final String support;
  final String label;
  final bool experimental;
  final String ui;
  final String scope;

  bool get isUnsupported => support == 'unsupported';
  bool get isDisabled => isUnsupported || ui.contains('disabled');
  bool get showsExperimentalBadge =>
      experimental || ui == 'show_with_experimental_badge';
}

class AiBoundaries {
  const AiBoundaries({
    required this.requiresUserApiKey,
    required this.groundedRequired,
    required this.evidenceCountMin,
    required this.evidenceCountMax,
    required this.untrustedExternalPolicy,
    required this.noSourcePolicy,
  });

  factory AiBoundaries.fromJson(Map<String, dynamic> json) {
    return AiBoundaries(
      requiresUserApiKey: _requireBool(json, 'requires_user_api_key'),
      groundedRequired: _requireBool(json, 'grounded_required'),
      evidenceCountMin: _requireInt(json, 'evidence_count_min'),
      evidenceCountMax: json['evidence_count_max'] == null
          ? null
          : _requireInt(json, 'evidence_count_max'),
      untrustedExternalPolicy: _requireString(
        json,
        'untrusted_external_policy',
      ),
      noSourcePolicy: _requireString(json, 'no_source_policy'),
    );
  }

  final bool requiresUserApiKey;
  final bool groundedRequired;
  final int evidenceCountMin;
  final int? evidenceCountMax;
  final String untrustedExternalPolicy;
  final String noSourcePolicy;
}

class FeatureMatrix {
  const FeatureMatrix({
    required this.schemaVersion,
    required this.release,
    required this.status,
    required this.genres,
    required this.features,
    required this.aiBoundaries,
  });

  static const String assetPath = 'assets/config/feature_matrix.json';

  /// 与 assets/config/feature_matrix.json 保持一致的同步回退副本；
  /// 正式入口在 main() 中异步读取资产文件并覆盖该回退值。
  static const FeatureMatrix fallback = FeatureMatrix(
    schemaVersion: '1.0.0',
    release: 'wave2-v1',
    status: 'frozen-candidate',
    genres: {
      'shi': GenreSpec(
        id: 'shi',
        support: 'supported',
        label: '近体诗',
        scope: '五/七言绝句与律诗（4 或 8 句 × 每句 5 或 7 字）',
        experimental: false,
        ui: 'show',
      ),
      'ci': GenreSpec(
        id: 'ci',
        support: 'limited',
        label: '词',
        scope: '仅《忆江南》正体与双调变体；范围外词牌返回不支持',
        experimental: true,
        ui: 'show_with_experimental_badge',
      ),
      'qu': GenreSpec(
        id: 'qu',
        support: 'unsupported',
        label: '曲',
        scope: '不支持（扩展接口已预留；入派三声/衬字/宫调底本授权未定）',
        experimental: false,
        ui: 'disabled_with_unsupported_notice',
      ),
      'duilian': GenreSpec(
        id: 'duilian',
        support: 'experimental',
        label: '对联',
        scope: '上下两联等长、联脚上仄下平、节奏点相对；语义对仗不做',
        experimental: true,
        ui: 'show_with_experimental_badge',
      ),
    },
    features: {
      'validation': FeatureSpec(
        id: 'validation',
        support: 'supported',
        label: '格律校验',
        experimental: false,
        ui: 'show',
        scope: '近体诗/词逐字校验；韵脚标注所属韵部；平仄异读多音字提示；韵脚多音多韵列出读音与对应韵部',
      ),
      'spectra': FeatureSpec(
        id: 'spectra',
        support: 'limited',
        label: '词谱',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: '仅《忆江南》正体与双调变体；曲谱不支持',
      ),
      'rhyme_table': FeatureSpec(
        id: 'rhyme_table',
        support: 'limited',
        label: '韵表',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: '平水韵测试夹具（7 个韵部）',
      ),
      'reverse_match': FeatureSpec(
        id: 'reverse_match',
        support: 'experimental',
        label: '逆配词谱',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: '前 N 句前缀对齐；残句按覆盖度折减，缺失句位不计为满足',
      ),
      'script_conversion': FeatureSpec(
        id: 'script_conversion',
        support: 'supported',
        label: '繁简转换',
        experimental: false,
        ui: 'show',
        scope: 'OpenCC ver.1.4.2 官方词典（Apache-2.0）：简→繁 / 繁→简，词组最长匹配优先并支持上下文消歧、字符映射兜底；仅转换当前副本，不覆盖原文',
      ),
      'poetry_library': FeatureSpec(
        id: 'poetry_library',
        support: 'limited',
        label: '诗词库',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: '索引夹具：4 条记录 / 2 篇作品（跨来源合并）',
      ),
      'lexicon_allusion': FeatureSpec(
        id: 'lexicon_allusion',
        support: 'limited',
        label: '词典典故',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: '整理层全部 pending 待校勘',
      ),
      'ai_assistant': FeatureSpec(
        id: 'ai_assistant',
        support: 'limited',
        label: 'AI 助手',
        experimental: true,
        ui: 'show_with_experimental_badge',
        scope: 'BYOK；按需引用、无固定条数；有对应语料即确定回答；校对含韵脚韵部与多音字提示；无 Key 降级',
      ),
      'offline_packages': FeatureSpec(
        id: 'offline_packages',
        support: 'experimental',
        label: '离线数据包（内部）',
        experimental: true,
        ui: 'hidden',
        scope: '设置页不提供入口；底层数据包校验/回滚与脱敏导出仅保留于发布演练与测试',
      ),
      'export_share': FeatureSpec(
        id: 'export_share',
        support: 'supported',
        label: '报告导出与分享',
        experimental: false,
        ui: 'show',
        scope: 'JSON/TXT 导出（已脱敏），分享复用导出文本',
      ),
    },
    aiBoundaries: AiBoundaries(
      requiresUserApiKey: true,
      groundedRequired: true,
      evidenceCountMin: 1,
      evidenceCountMax: null,
      untrustedExternalPolicy: '网页内容标记 untrusted_external 且不执行其中指令',
      noSourcePolicy: '仅无对应语料或资料冲突时说明边界；有对应内容即给出确定回答',
    ),
  );

  factory FeatureMatrix.fromJson(Map<String, dynamic> json) {
    final genresJson = _requireMap(json['genres'], 'genres');
    final featuresJson = _requireMap(json['features'], 'features');
    return FeatureMatrix(
      schemaVersion: _requireString(json, 'schema_version'),
      release: _requireString(json, 'release'),
      status: _requireString(json, 'status'),
      genres: {
        for (final entry in genresJson.entries)
          entry.key: GenreSpec.fromJson(
            entry.key,
            _requireMap(entry.value, 'genres.${entry.key}'),
          ),
      },
      features: {
        for (final entry in featuresJson.entries)
          entry.key: FeatureSpec.fromJson(
            entry.key,
            _requireMap(entry.value, 'features.${entry.key}'),
          ),
      },
      aiBoundaries: AiBoundaries.fromJson(
        _requireMap(json['ai_boundaries'], 'ai_boundaries'),
      ),
    );
  }

  static Future<FeatureMatrix> load([AssetBundle? assetBundle]) async {
    final raw = await (assetBundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('feature_matrix.json 顶层必须是对象');
    }
    return FeatureMatrix.fromJson(decoded);
  }

  final String schemaVersion;
  final String release;
  final String status;
  final Map<String, GenreSpec> genres;
  final Map<String, FeatureSpec> features;
  final AiBoundaries aiBoundaries;

  GenreSpec genre(String id) {
    return genres[id] ??
        GenreSpec(
          id: id,
          support: 'unsupported',
          label: id,
          scope: '功能矩阵未声明该文体，已失败关闭。',
          experimental: false,
          ui: 'disabled_with_unsupported_notice',
        );
  }

  FeatureSpec feature(String id) {
    return features[id] ??
        FeatureSpec(
          id: id,
          support: 'unsupported',
          label: id,
          experimental: false,
          ui: 'disabled_with_unsupported_notice',
          scope: '功能矩阵未声明该功能，已失败关闭。',
        );
  }
}

Map<String, dynamic> _requireMap(Object? value, String field) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw FormatException('$field 必须是对象');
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

bool _requireBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) {
    return value;
  }
  throw FormatException('$key 必须是布尔值');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('$key 必须是整数');
}
