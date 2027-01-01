import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/services.dart';

import '../core/adapter_exceptions.dart';
import '../core/adapters.dart';
import '../features/spectra/spectra_models.dart';

class BundledDataException extends AdapterException {
  const BundledDataException(String message)
    : super(message, code: 'BUNDLED_DATA');
}

/// 生产模式谱韵适配器：从安装包内置资产加载 **真实词谱（806 词牌/2241 谱式）**
/// 与 **平水韵 106 部**，不依赖网络，也不引用任何 mock 适配器。
class BundledSpectraAdapter implements SpectraAdapter {
  BundledSpectraAdapter({AssetBundle? assetBundle})
    : _assetBundle = assetBundle ?? rootBundle;

  static const String spectrumAsset = 'assets/data/spectrum_bundled.json.gz';
  static const String rhymeAsset = 'assets/data/rhyme_bundled.json.gz';
  static const String reverseAsset = 'assets/data/reverse_match_samples.json';
  static const String scriptAsset = 'assets/data/opencc_bundled.json.gz';

  final AssetBundle _assetBundle;
  SpectraDataBundle? _cached;

  String debugLabel() => 'bundled_spectra';

  @override
  Future<SpectraDataBundle> loadAll() async {
    final cached = _cached;
    if (cached != null) {
      return cached;
    }
    try {
      final spectrum = SpectrumDataset.fromJson(
        await _loadGzMap(spectrumAsset),
      );
      final rhyme = RhymeDataset.fromJson(await _loadGzMap(rhymeAsset));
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
      _cached = bundle;
      return bundle;
    } on BundledDataException {
      rethrow;
    } catch (error) {
      throw BundledDataException('内置词谱/韵表数据加载失败：$error');
    }
  }

  Future<Map<String, dynamic>> _loadGzMap(String assetPath) async {
    final data = await _assetBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final text = utf8.decode(gzip.decode(bytes));
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw BundledDataException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _loadMap(String assetPath) async {
    final raw = await _assetBundle.loadString(assetPath);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw BundledDataException('$assetPath 顶层必须是 JSON 对象。');
    }
    return decoded;
  }
}
