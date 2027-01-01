import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/services.dart';

import '../core/adapter_exceptions.dart';
import '../core/adapters.dart';
import '../core/mock_runtime_guard.dart';
import '../features/spectra/spectra_models.dart';

class SpectraMockException extends AdapterException {
  const SpectraMockException(String message)
    : super(message, code: 'SPECTRA_MOCK');
}

class SpectraMockAdapter implements SpectraAdapter {
  static const String kMockSentinel = 'GELV_MOCK_SENTINEL_7f3c';

  SpectraMockAdapter({
    AssetBundle? assetBundle,
    this.simulateFailure = false,
    this.loadDelay = Duration.zero,
  }) : _assetBundle = assetBundle ?? rootBundle {
    MockRuntimeGuard.assertAllowed('SpectraMockAdapter');
  }

  static const String spectrumAsset = 'assets/mock/ci_spectrum.json';
  static const String rhymeAsset = 'assets/mock/rhyme_ping_shui_106.json';
  static const String reverseAsset = 'assets/mock/reverse_match_samples.json';
  static const String scriptAsset = 'assets/data/opencc_bundled.json.gz';

  final AssetBundle _assetBundle;
  final bool simulateFailure;
  final Duration loadDelay;
  SpectraDataBundle? _cachedBundle;

  String debugLabel() => kMockSentinel;

  @override
  Future<SpectraDataBundle> loadAll() async {
    final cached = _cachedBundle;
    if (cached != null) {
      return cached;
    }
    if (loadDelay > Duration.zero) {
      await Future<void>.delayed(loadDelay);
    }
    if (simulateFailure) {
      throw const SpectraMockException('模拟谱韵数据加载失败，请稍后重试。');
    }
    final spectrum = SpectrumDataset.fromJson(await _loadMap(spectrumAsset));
    final rhyme = RhymeDataset.fromJson(await _loadMap(rhymeAsset));
    final reverseSamples = ReverseSampleDataset.fromJson(
      await _loadMap(reverseAsset),
    );
    final scriptMapping = ScriptMappingDataset.fromJson(
      await _loadGzMap(scriptAsset),
    );
    final bundle = SpectraDataBundle(
      spectrum: spectrum,
      rhyme: rhyme,
      reverseSamples: reverseSamples,
      scriptMapping: scriptMapping,
    );
    _cachedBundle = bundle;
    return bundle;
  }

  Future<Map<String, dynamic>> _loadMap(String assetPath) async {
    final raw = await _assetBundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw SpectraMockException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _loadGzMap(String assetPath) async {
    final data = await _assetBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final decoded = jsonDecode(utf8.decode(gzip.decode(bytes)));
    if (decoded is! Map<String, dynamic>) {
      throw SpectraMockException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }
}
