import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../features/reference/reference_models.dart';
import 'adapter_exceptions.dart';
import 'adapters.dart';
import 'app_config.dart';

class RemoteReferenceException extends AdapterException {
  const RemoteReferenceException(
    String message, {
    super.code = 'REMOTE_REFERENCE',
  }) : super(message);
}

/// 在线资料库适配器：诗词库、词典、典故等不随安装包分发，
/// 运行时从 `GELV_DATA_BASE_URL` 指向的静态数据服务拉取：
///   - 单文件模式（地址以 `.json` 结尾）：读取含 manifest 与 records 的对象；
///   - 目录模式：{base}/records_poetry.json、records_lexicon.json、
///     records_allusion.json、index_manifest.json。
///
/// 未显式配置自定义地址时，默认数据源会在多个 jsDelivr CDN 镜像之间
/// 探测可达性并回退重试；显式配置的自定义地址只访问该地址，不切换主机。
class RemoteReferenceAdapter implements ReferenceAdapter {
  RemoteReferenceAdapter({
    String? baseUrl,
    this.timeout = const Duration(seconds: 25),
    Duration? totalTimeout,
    Duration? probeTimeout,
    List<String>? fallbackBaseUrls,
    int maxRounds = 2,
    Future<Directory> Function()? cacheDirectoryProvider,
    this.cacheTtl = const Duration(hours: 12),
  }) : baseUrl = (baseUrl ?? AppConfig.dataBaseUrl).trim(),
       _baseUrlArgument = baseUrl,
       totalTimeout = totalTimeout ?? const Duration(seconds: 45),
       probeTimeout = probeTimeout ?? const Duration(seconds: 1),
       fallbackBaseUrls = fallbackBaseUrls ?? const [],
       maxRounds = maxRounds < 1 ? 1 : maxRounds,
       _cacheDirectoryProvider = cacheDirectoryProvider;

  static const String defaultBundleUrl =
      'https://cdn.jsdelivr.net/gh/Huaixiangxxxhc/gelv-online-data@main/gelv-online-bundle.json';

  static const List<String> _defaultMirrorHosts = [
    'cdn.jsdelivr.net',
    'gcore.jsdelivr.net',
    'testingcf.jsdelivr.net',
    'fastly.jsdelivr.net',
  ];

  final String baseUrl;
  final Duration timeout;
  final Duration totalTimeout;
  final Duration probeTimeout;
  final List<String> fallbackBaseUrls;
  final int maxRounds;
  final Duration cacheTtl;
  final Future<Directory> Function()? _cacheDirectoryProvider;
  final String? _baseUrlArgument;
  ReferenceIndexData? _cached;
  Future<ReferenceIndexData>? _inFlight;
  bool _refreshInFlight = false;

  String debugLabel() => 'remote_reference';

  @override
  Future<ReferenceIndexData> loadAll() {
    final cached = _cached;
    if (cached != null) {
      return Future<ReferenceIndexData>.value(cached);
    }
    final inFlight = _inFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _loadAllInternal();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<ReferenceIndexData> _loadAllInternal() async {
    if (baseUrl.isEmpty) {
      throw const RemoteReferenceException(
        '未配置在线资料数据源（GELV_DATA_BASE_URL）。'
        '请使用 --dart-define=GELV_DATA_BASE_URL=<静态数据基址> 构建，'
        '或稍后重试；词谱与韵表已内置于安装包，无需联网。',
        code: 'REMOTE_NOT_CONFIGURED',
      );
    }

    final candidates = _resolveCandidates();
    if (candidates.isEmpty) {
      throw const RemoteReferenceException(
        '未配置可用的在线资料地址，请检查 GELV_DATA_BASE_URL。',
        code: 'REMOTE_NOT_CONFIGURED',
      );
    }
    final normalizedBase = _normalizeBase(baseUrl);
    final implicitDefault =
        _baseUrlArgument == null && normalizedBase == defaultBundleUrl;
    final cacheAllowed = _cacheDirectoryProvider != null || implicitDefault;
    if (cacheAllowed) {
      final disk = await _readDiskCache(normalizedBase);
      if (disk != null) {
        _cached = disk.data;
        if (disk.fresh) {
          return disk.data;
        }
        // 缓存已过期：先立即返回可用数据，同时后台刷新；网络失败也不影响打开资料页。
        _refreshFromNetworkInBackground(
          candidates,
          normalizedBase,
          cacheAllowed,
        );
        return disk.data;
      }
    }
    return _fetchFromNetwork(candidates, normalizedBase, cacheAllowed);
  }

  void _refreshFromNetworkInBackground(
    List<String> candidates,
    String normalizedBase,
    bool cacheAllowed,
  ) {
    if (_refreshInFlight) {
      return;
    }
    _refreshInFlight = true;
    unawaited(() async {
      try {
        await _fetchFromNetwork(candidates, normalizedBase, cacheAllowed);
      } catch (_) {
        // 刷新失败时保留过期缓存，下一次打开仍可用旧数据。
      } finally {
        _refreshInFlight = false;
      }
    }());
  }

  Future<ReferenceIndexData> _fetchFromNetwork(
    List<String> candidates,
    String normalizedBase,
    bool cacheAllowed,
  ) async {
    final stopwatch = Stopwatch()..start();
    final probeBudget = probeTimeout < totalTimeout
        ? probeTimeout
        : totalTimeout;
    final ordered = await _orderCandidatesByReachability(
      candidates,
      probeBudget,
    );
    final failures = <_CandidateFailure>[];
    var timedOut = false;

    for (var round = 0; round < maxRounds; round++) {
      for (final candidate in ordered) {
        final remaining = totalTimeout - stopwatch.elapsed;
        if (remaining <= Duration.zero) {
          timedOut = true;
          break;
        }
        final budget = remaining < timeout ? remaining : timeout;
        try {
          final fetched = await _attemptCandidate(candidate, budget);
          _cached = fetched.data;
          if (cacheAllowed && fetched.rawJson != null) {
            await _writeDiskCache(normalizedBase, fetched.rawJson!);
          }
          return fetched.data;
        } on TimeoutException {
          failures.add(
            _CandidateFailure(
              candidate,
              '请求超时（单次上限 ${_formatDuration(budget)}）',
            ),
          );
          if (stopwatch.elapsed >= totalTimeout) {
            timedOut = true;
          }
        } catch (error) {
          failures.add(_CandidateFailure(candidate, _errorMessage(error)));
        }
      }
      if (timedOut || stopwatch.elapsed >= totalTimeout) {
        timedOut = true;
        break;
      }
    }

    throw _finalError(
      candidates: candidates,
      failures: failures,
      timedOut: timedOut,
    );
  }

  List<String> _resolveCandidates() {
    if (baseUrl.isEmpty) {
      return const [];
    }
    final normalizedBase = _normalizeBase(baseUrl);
    final fallback = [
      for (final value in fallbackBaseUrls)
        if (value.trim().isNotEmpty) _normalizeBase(value.trim()),
    ];
    if (fallback.isNotEmpty) {
      return _dedupe([normalizedBase, ...fallback]);
    }

    final isImplicitDefault =
        _baseUrlArgument == null && normalizedBase == defaultBundleUrl;
    if (!isImplicitDefault) {
      // 显式自定义地址必须直接访问，不擅自切换主机。
      return [normalizedBase];
    }

    final defaultUri = Uri.parse(defaultBundleUrl);
    return _dedupe([
      for (final host in _defaultMirrorHosts)
        defaultUri.replace(host: host).toString(),
    ]);
  }

  String _normalizeBase(String value) {
    final trimmed = value.trim();
    if (_isBundleUrl(trimmed)) {
      return trimmed;
    }
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  List<String> _dedupe(Iterable<String> values) {
    final result = <String>[];
    for (final value in values) {
      if (value.isNotEmpty && !result.contains(value)) {
        result.add(value);
      }
    }
    return result;
  }

  Future<List<String>> _orderCandidatesByReachability(
    List<String> candidates,
    Duration probeBudget,
  ) async {
    if (candidates.length <= 1 || probeBudget <= Duration.zero) {
      return candidates;
    }
    final client = HttpClient()
      ..connectionTimeout = probeBudget
      ..autoUncompress = true;
    try {
      final reachable = await Future.wait([
        for (final candidate in candidates)
          _probeCandidate(client, candidate, probeBudget),
      ]);
      final online = <String>[];
      final offline = <String>[];
      for (var index = 0; index < candidates.length; index++) {
        (reachable[index] ? online : offline).add(candidates[index]);
      }
      return [...online, ...offline];
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _probeCandidate(
    HttpClient client,
    String candidate,
    Duration probeBudget,
  ) async {
    final uri = Uri.tryParse(
      _isBundleUrl(candidate) ? candidate : '$candidate/index_manifest.json',
    );
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return false;
    }
    try {
      final request = await client.headUrl(uri).timeout(probeBudget);
      final response = await request.close().timeout(probeBudget);
      await response.drain<void>().timeout(probeBudget);
      final status = response.statusCode;
      return (status >= HttpStatus.ok && status < HttpStatus.multipleChoices) ||
          status == HttpStatus.methodNotAllowed;
    } catch (_) {
      return false;
    }
  }

  Future<_FetchedReference> _attemptCandidate(
    String candidate,
    Duration budget,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = budget
      ..autoUncompress = true;
    try {
      return await _loadFromBase(client, candidate).timeout(budget);
    } finally {
      client.close(force: true);
    }
  }

  Future<_FetchedReference> _loadFromBase(
    HttpClient client,
    String base,
  ) async {
    if (_isBundleUrl(base)) {
      String? rawJson;
      final bundle = await _getJson(
        client,
        base,
        onRawText: (text) => rawJson = text,
      );
      return _FetchedReference(_parseBundle(bundle), rawJson);
    }
    final poetryDoc = await _getJson(client, '$base/records_poetry.json');
    final lexiconDoc = await _getJson(client, '$base/records_lexicon.json');
    final allusionDoc = await _getJson(client, '$base/records_allusion.json');
    final manifestDoc = await _getJson(client, '$base/index_manifest.json');
    return _FetchedReference(
      _buildIndexData(
        manifestDoc: manifestDoc,
        poetryRecords: _records(poetryDoc).map(PoetryRecord.fromJson),
        allLexicon: _records(lexiconDoc).map(LexiconRecord.fromJson),
        allusionRecords: _records(allusionDoc).map(AllusionRecord.fromJson),
      ),
      null,
    );
  }

  bool _isBundleUrl(String value) {
    final uri = Uri.tryParse(value);
    final path = uri?.path ?? value;
    return path.toLowerCase().endsWith('.json');
  }

  ReferenceIndexData _parseBundle(Map<String, dynamic> bundle) {
    final manifestRaw = bundle['manifest'];
    if (manifestRaw is! Map<String, dynamic>) {
      throw const RemoteReferenceException('在线资料包缺少 manifest 对象。');
    }
    final recordsRaw = bundle['records'];
    if (recordsRaw is! Map<String, dynamic>) {
      throw const RemoteReferenceException('在线资料包缺少 records 对象。');
    }
    final poetryRecords = _recordList(
      recordsRaw['poetry'],
      'records.poetry',
    ).map(PoetryRecord.fromJson);
    final allLexicon = _recordList(
      recordsRaw['lexicon'],
      'records.lexicon',
    ).map(LexiconRecord.fromJson);
    final allusionRecords = _recordList(
      recordsRaw['allusion'],
      'records.allusion',
    ).map(AllusionRecord.fromJson);
    return _buildIndexData(
      manifestDoc: manifestRaw,
      poetryRecords: poetryRecords,
      allLexicon: allLexicon,
      allusionRecords: allusionRecords,
      explicitTongjiazi: recordsRaw['tongjiazi'] == null
          ? null
          : _recordList(
              recordsRaw['tongjiazi'],
              'records.tongjiazi',
            ).map(LexiconRecord.fromJson),
    );
  }

  ReferenceIndexData _buildIndexData({
    required Map<String, dynamic> manifestDoc,
    required Iterable<PoetryRecord> poetryRecords,
    required Iterable<LexiconRecord> allLexicon,
    required Iterable<AllusionRecord> allusionRecords,
    Iterable<LexiconRecord>? explicitTongjiazi,
  }) {
    final lexicon = allLexicon.toList(growable: false);
    final tongjiazi = explicitTongjiazi?.toList(growable: false);
    return ReferenceIndexData(
      manifest: ReferenceIndexManifest.fromJson(manifestDoc),
      poetryWorks: groupPoetryRecords(poetryRecords.toList(growable: false)),
      lexiconRecords: lexicon
          .where((record) => !record.isTongjiazi)
          .toList(growable: false),
      tongjiaziRecords:
          tongjiazi ??
          lexicon.where((record) => record.isTongjiazi).toList(growable: false),
      allusionRecords: allusionRecords.toList(growable: false),
    );
  }

  Future<Map<String, dynamic>> _getJson(
    HttpClient client,
    String url, {
    void Function(String text)? onRawText,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw RemoteReferenceException('在线资料地址无效：$url');
    }
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw RemoteReferenceException(
        '在线资料请求失败：$url（HTTP ${response.statusCode}）',
      );
    }
    final text = await response.transform(utf8.decoder).join();
    onRawText?.call(text);
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw RemoteReferenceException('$url 返回内容顶层不是 JSON 对象。');
    }
    return decoded;
  }

  Future<Directory?> _cacheDirectory() async {
    try {
      final provider = _cacheDirectoryProvider;
      if (provider != null) {
        return await provider();
      }
      if (_baseUrlArgument != null) {
        return null;
      }
      final support = await getApplicationSupportDirectory();
      return Directory(
        '${support.path}${Platform.pathSeparator}gelv_data_cache',
      );
    } catch (_) {
      return null;
    }
  }

  Future<_DiskCacheRead?> _readDiskCache(String normalizedBase) async {
    try {
      final dir = await _cacheDirectory();
      if (dir == null) {
        return null;
      }
      final metaFile = File(
        '${dir.path}${Platform.pathSeparator}online_reference_meta.json',
      );
      final dataFile = File(
        '${dir.path}${Platform.pathSeparator}online_reference_bundle.json',
      );
      if (!await metaFile.exists() || !await dataFile.exists()) {
        return null;
      }
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map<String, dynamic> ||
          meta['base_url'] != normalizedBase ||
          meta['saved_at_ms'] is! int) {
        return null;
      }
      final age =
          DateTime.now().millisecondsSinceEpoch - (meta['saved_at_ms'] as int);
      final fresh = cacheTtl <= Duration.zero || age <= cacheTtl.inMilliseconds;
      final raw = await dataFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return _DiskCacheRead(_parseBundle(decoded), fresh);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskCache(String normalizedBase, String rawJson) async {
    try {
      final dir = await _cacheDirectory();
      if (dir == null) {
        return;
      }
      await dir.create(recursive: true);
      final dataFile = File(
        '${dir.path}${Platform.pathSeparator}online_reference_bundle.json',
      );
      final metaFile = File(
        '${dir.path}${Platform.pathSeparator}online_reference_meta.json',
      );
      await dataFile.writeAsString(rawJson, flush: false);
      await metaFile.writeAsString(
        jsonEncode({
          'base_url': normalizedBase,
          'saved_at_ms': DateTime.now().millisecondsSinceEpoch,
        }),
        flush: true,
      );
    } catch (_) {
      // 磁盘缓存是性能优化，不是正确性依赖；写入失败时忽略。
    }
  }

  List<Map<String, dynamic>> _records(Map<String, dynamic> doc) {
    final raw = doc['records'];
    if (raw is! List) {
      throw const RemoteReferenceException('在线资料缺少 records 数组。');
    }
    return _recordList(raw, 'records');
  }

  List<Map<String, dynamic>> _recordList(Object? raw, String field) {
    if (raw is! List) {
      throw RemoteReferenceException('在线资料缺少 $field 数组。');
    }
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          item
        else
          throw RemoteReferenceException('$field[] 必须是对象。'),
    ];
  }

  String _errorMessage(Object error) {
    if (error is AdapterException) {
      return error.message;
    }
    if (error is SocketException) {
      return '网络连接失败：${error.message}';
    }
    if (error is HandshakeException) {
      return 'TLS 握手失败：${error.message}';
    }
    if (error is FormatException) {
      return '数据格式错误：${error.message}';
    }
    return error.toString();
  }

  RemoteReferenceException _finalError({
    required List<String> candidates,
    required List<_CandidateFailure> failures,
    required bool timedOut,
  }) {
    final hosts = <String>{
      for (final candidate in candidates) _displayHost(candidate),
    };
    final last = failures.isEmpty ? null : failures.last;
    final prefix = timedOut
        ? '在线资料库加载超时（总时限 ${_formatDuration(totalTimeout)}）'
        : '在线资料库加载失败';
    final buffer = StringBuffer(prefix);
    buffer.write('，已尝试 ${hosts.length} 个地址');
    if (failures.isNotEmpty) {
      buffer.write('、${failures.length} 次请求');
    }
    if (hosts.length > 1) {
      buffer.write('（${hosts.join(' / ')}）');
    }
    if (last != null) {
      buffer.write('。最后错误：${_displayHost(last.url)}：${last.detail}');
    }
    buffer.write('。请检查网络、DNS 或切换网络后重试；词谱与韵表已内置于安装包，无需联网。');
    return RemoteReferenceException(
      buffer.toString(),
      code: timedOut ? 'REMOTE_LOAD_TIMEOUT' : 'REMOTE_LOAD_FAILED',
    );
  }

  String _displayHost(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      return value;
    }
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  String _formatDuration(Duration value) {
    final milliseconds = value.inMilliseconds;
    if (milliseconds < 1000) {
      return '$milliseconds 毫秒';
    }
    final seconds = milliseconds / 1000;
    return seconds == seconds.roundToDouble()
        ? '${seconds.toInt()} 秒'
        : '${seconds.toStringAsFixed(1)} 秒';
  }
}

class _CandidateFailure {
  const _CandidateFailure(this.url, this.detail);

  final String url;
  final String detail;
}

class _FetchedReference {
  const _FetchedReference(this.data, this.rawJson);

  final ReferenceIndexData data;
  final String? rawJson;
}

class _DiskCacheRead {
  const _DiskCacheRead(this.data, this.fresh);

  final ReferenceIndexData data;
  final bool fresh;
}
