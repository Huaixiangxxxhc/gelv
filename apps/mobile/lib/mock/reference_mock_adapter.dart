import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/adapter_exceptions.dart';
import '../core/adapters.dart';
import '../core/mock_runtime_guard.dart';
import '../features/reference/reference_models.dart';

class ReferenceMockException extends AdapterException {
  const ReferenceMockException(String message)
    : super(message, code: 'REFERENCE_MOCK');
}

class ReferenceMockAdapter implements ReferenceAdapter {
  static const String kMockSentinel = 'GELV_MOCK_SENTINEL_7f3c';

  ReferenceMockAdapter({
    AssetBundle? assetBundle,
    this.simulateFailure = false,
    this.loadDelay = Duration.zero,
  }) : _assetBundle = assetBundle ?? rootBundle {
    MockRuntimeGuard.assertAllowed('ReferenceMockAdapter');
  }

  static const String poetryAsset = 'assets/mock/index/records_poetry.json';
  static const String lexiconAsset = 'assets/mock/index/records_lexicon.json';
  static const String allusionAsset = 'assets/mock/index/records_allusion.json';
  static const String manifestAsset = 'assets/mock/index/index_manifest.json';

  final AssetBundle _assetBundle;
  final bool simulateFailure;
  final Duration loadDelay;
  ReferenceIndexData? _cached;

  String debugLabel() => kMockSentinel;

  @override
  Future<ReferenceIndexData> loadAll() async {
    final cached = _cached;
    if (cached != null) {
      return cached;
    }
    if (loadDelay > Duration.zero) {
      await Future<void>.delayed(loadDelay);
    }
    if (simulateFailure) {
      throw const ReferenceMockException('模拟资料库加载失败，请稍后重试。');
    }
    final poetryDoc = await _loadMap(poetryAsset);
    final lexiconDoc = await _loadMap(lexiconAsset);
    final allusionDoc = await _loadMap(allusionAsset);
    final manifestDoc = await _loadMap(manifestAsset);

    final poetryRecords = _records(poetryDoc)
        .map(PoetryRecord.fromJson)
        .toList(growable: false);
    final allLexicon = _records(lexiconDoc)
        .map(LexiconRecord.fromJson)
        .toList(growable: false);
    final allusionRecords = _records(allusionDoc)
        .map(AllusionRecord.fromJson)
        .toList(growable: false);

    final data = ReferenceIndexData(
      manifest: ReferenceIndexManifest.fromJson(manifestDoc),
      poetryWorks: groupPoetryRecords(poetryRecords),
      lexiconRecords: allLexicon
          .where((record) => !record.isTongjiazi)
          .toList(growable: false),
      tongjiaziRecords: allLexicon
          .where((record) => record.isTongjiazi)
          .toList(growable: false),
      allusionRecords: allusionRecords,
    );
    _cached = data;
    return data;
  }

  Future<Map<String, dynamic>> _loadMap(String assetPath) async {
    final raw = await _assetBundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw ReferenceMockException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }

  List<Map<String, dynamic>> _records(Map<String, dynamic> doc) {
    final raw = doc['records'];
    if (raw is! List) {
      throw const ReferenceMockException('索引夹具缺少 records 数组。');
    }
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          item
        else
          throw const ReferenceMockException('records[] 必须是对象。'),
    ];
  }
}
