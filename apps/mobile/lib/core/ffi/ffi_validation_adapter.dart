import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../../models/validation_report.dart';
import '../app_config.dart';
import '../engine_examples.dart';
import '../validation_adapter.dart';
import 'ffi_validation_exception.dart';

export 'ffi_validation_exception.dart';

const int _expectedAbiVersion = 1;
const String _datapackAsset = 'assets/data/poetry_datapack.json';
const String _spectrumAsset = 'assets/data/spectrum_bundled.json.gz';
const String _rhymeAsset = 'assets/data/rhyme_bundled.json.gz';

typedef _AbiVersionNative = Uint32 Function();
typedef _AbiVersionDart = int Function();

typedef _LastErrorNative = Pointer<Utf8> Function();
typedef _LastErrorDart = Pointer<Utf8> Function();

typedef _PackCreateNative = Pointer<Void> Function(Pointer<Utf8>);
typedef _PackCreateDart = Pointer<Void> Function(Pointer<Utf8>);

typedef _PackDestroyNative = Void Function(Pointer<Void>);
typedef _PackDestroyDart = void Function(Pointer<Void>);

typedef _ValidateNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _ValidateDart = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);

typedef _StringFreeNative = Void Function(Pointer<Utf8>);
typedef _StringFreeDart = void Function(Pointer<Utf8>);

class _MetreFfiBindings {
  _MetreFfiBindings._({
    required this.abiVersion,
    required this.lastError,
    required this.packCreate,
    required this.packDestroy,
    required this.validate,
    required this.stringFree,
  });

  factory _MetreFfiBindings.open(DynamicLibrary library) {
    return _MetreFfiBindings._(
      abiVersion: library.lookupFunction<_AbiVersionNative, _AbiVersionDart>(
        'metre_ffi_abi_version',
      ),
      lastError: library.lookupFunction<_LastErrorNative, _LastErrorDart>(
        'metre_ffi_last_error',
      ),
      packCreate: library.lookupFunction<_PackCreateNative, _PackCreateDart>(
        'metre_pack_create',
      ),
      packDestroy: library.lookupFunction<_PackDestroyNative, _PackDestroyDart>(
        'metre_pack_destroy',
      ),
      validate: library.lookupFunction<_ValidateNative, _ValidateDart>(
        'metre_validate',
      ),
      stringFree: library.lookupFunction<_StringFreeNative, _StringFreeDart>(
        'metre_string_free',
      ),
    );
  }

  final _AbiVersionDart abiVersion;
  final _LastErrorDart lastError;
  final _PackCreateDart packCreate;
  final _PackDestroyDart packDestroy;
  final _ValidateDart validate;
  final _StringFreeDart stringFree;
}

class FfiValidationAdapter implements ValidationAdapter {
  FfiValidationAdapter({
    String? libraryPathOverride,
    String? datapackJsonOverride,
    AssetBundle? assetBundle,
  }) : _libraryPathOverride = libraryPathOverride,
       _datapackJsonOverride = datapackJsonOverride,
       _assetBundle = assetBundle ?? rootBundle;

  final String? _libraryPathOverride;
  final String? _datapackJsonOverride;
  final AssetBundle _assetBundle;
  final Map<String, int> _callCounts = {};

  _MetreFfiBindings? _bindings;
  Pointer<Void>? _pack;
  bool _initialized = false;

  @override
  bool get isMock => false;

  Map<String, int> get debugCallCounts => Map.unmodifiable(_callCounts);

  @override
  String debugLabel() => 'ffi_metre_ffi';

  @override
  Future<String> loadExampleText(EngineSnapshotExample example) async {
    return example.sampleText;
  }

  @override
  Future<ValidationReport> validate({
    required String text,
    required ValidationProfile profile,
    Genre genre = Genre.auto,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    await _ensureInitialized();
    final bindings = _bindings!;
    final pack = _pack!;
    final request = jsonEncode({
      'text': text,
      'genre': genre.wireValue,
      'profile': profile.wireValue,
      'include_explain': true,
    });
    final requestPointer = request.toNativeUtf8();
    Pointer<Utf8> responsePointer;
    try {
      _count('metre_validate');
      responsePointer = bindings.validate(pack, requestPointer);
    } finally {
      malloc.free(requestPointer);
    }
    if (responsePointer == nullptr) {
      throw FfiValidationException(
        code: 'NULL_RESPONSE',
        message: 'FFI 校验返回空指针。',
      );
    }
    String raw;
    try {
      raw = responsePointer.toDartString();
    } finally {
      _count('metre_string_free');
      bindings.stringFree(responsePointer);
    }

    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FfiValidationException(
        code: 'INVALID_FFI_RESPONSE',
        message: 'FFI 返回内容不是合法 JSON。',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FfiValidationException(
        code: 'INVALID_FFI_RESPONSE',
        message: 'FFI 返回内容不是 JSON 对象。',
      );
    }
    if (decoded['ok'] == true) {
      final report = decoded['report'];
      if (report is! Map<String, dynamic>) {
        throw const FfiValidationException(
          code: 'INVALID_FFI_RESPONSE',
          message: 'FFI 成功信封缺少 report。',
        );
      }
      try {
        return ValidationReport.fromJson(report);
      } on FormatException catch (error) {
        throw FfiValidationException(
          code: 'INVALID_REPORT',
          message: '校验报告不符合契约：${error.message}',
        );
      }
    }
    final error = decoded['error'];
    if (error is Map<String, dynamic>) {
      throw FfiValidationException(
        code: error['code'] is String ? error['code']! as String : 'FFI_ERROR',
        message: error['message'] is String
            ? error['message']! as String
            : 'FFI 校验失败。',
        retryable: error['retryable'] == true,
      );
    }
    throw const FfiValidationException(
      code: 'INVALID_FFI_RESPONSE',
      message: 'FFI 错误信封格式不完整。',
    );
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) {
      return;
    }
    _bindings = _openBindings();
    _count('metre_ffi_abi_version');
    final abiVersion = _bindings!.abiVersion();
    if (abiVersion != _expectedAbiVersion) {
      throw FfiValidationException(
        code: 'ABI_UNSUPPORTED',
        message: 'metre_ffi ABI 版本不兼容：期望 $_expectedAbiVersion，实际 $abiVersion。',
      );
    }

    final datapack = await _loadPackJson();
    final datapackPointer = datapack.toNativeUtf8();
    try {
      _count('metre_pack_create');
      final pack = _bindings!.packCreate(datapackPointer);
      if (pack == nullptr) {
        final lastError = _lastError();
        throw FfiValidationException(
          code: 'INVALID_DATAPACK',
          message: lastError.isEmpty
              ? '数据包无法加载，metre_pack_create 返回空指针。'
              : lastError,
        );
      }
      _pack = pack;
      _initialized = true;
    } finally {
      malloc.free(datapackPointer);
    }
  }

  _MetreFfiBindings _openBindings() {
    final library = _openLibrary();
    try {
      return _MetreFfiBindings.open(library);
    } on ArgumentError catch (error) {
      throw FfiValidationException(
        code: 'SYMBOL_NOT_FOUND',
        message: 'metre_ffi 缺少必需导出符号：${error.message}',
      );
    }
  }

  DynamicLibrary _openLibrary() {
    final explicitPath = (_libraryPathOverride ?? AppConfig.ffiLibPath).trim();
    if (explicitPath.isNotEmpty) {
      // soname（如 Android 的 libmetre_ffi.so、Windows 的 metre_ffi.dll）不是文件路径，
      // 必须交给系统动态链接器按库名搜索，不能转成 File(...).absolute 后按路径打开。
      if (!explicitPath.contains('/') && !explicitPath.contains('\\')) {
        return _openSoname(explicitPath);
      }
      return _openPath(explicitPath);
    }
    if (Platform.isWindows) {
      final executableDir = File(Platform.resolvedExecutable).parent.path;
      final candidates = [
        '$executableDir${Platform.pathSeparator}metre_ffi.dll',
        '${Directory.current.path}${Platform.pathSeparator}metre_ffi.dll',
      ];
      for (final candidate in candidates) {
        if (File(candidate).existsSync()) {
          return _openPath(candidate);
        }
      }
      // 兜底：让系统链接器按库名在 PATH 中查找。
      return _openSoname('metre_ffi.dll');
    }
    if (Platform.isAndroid) {
      return _openSoname('libmetre_ffi.so');
    }
    if (Platform.isIOS) {
      return DynamicLibrary.process();
    }
    throw FfiValidationException(
      code: 'PLATFORM_NOT_SUPPORTED',
      message: '当前平台 ${Platform.operatingSystem} 不支持本地 FFI 加载。',
    );
  }

  DynamicLibrary _openPath(String path) {
    try {
      final file = File(path);
      return DynamicLibrary.open(
        file.isAbsolute ? file.path : file.absolute.path,
      );
    } catch (error) {
      throw FfiValidationException(
        code: 'LIBRARY_NOT_FOUND',
        message: '无法加载 metre_ffi 动态库：$path（$error）',
      );
    }
  }

  DynamicLibrary _openSoname(String name) {
    try {
      return DynamicLibrary.open(name);
    } catch (error) {
      final hint = Platform.isAndroid
          ? '。请确认设备 ABI 与安装包内 lib/<abi>/libmetre_ffi.so 匹配'
          : Platform.isWindows
          ? '。请确认 metre_ffi.dll 与可执行文件同目录且不缺运行库'
          : '';
      throw FfiValidationException(
        code: 'LIBRARY_NOT_FOUND',
        message: '无法加载 metre_ffi 动态库：$name$hint（$error）',
      );
    }
  }

  String _lastError() {
    _count('metre_ffi_last_error');
    final pointer = _bindings!.lastError();
    if (pointer == nullptr) {
      return '';
    }
    return pointer.toDartString();
  }

  void _count(String functionName) {
    _callCounts[functionName] = (_callCounts[functionName] ?? 0) + 1;
  }

  /// 生产数据包 = 近体诗字音夹具 + 内置词谱 + 内置韵表（平水韵/词林正韵）。
  ///
  /// `poetry_datapack.json` 保持与 `metre-core` 夹具字节一致，词谱与韵表
  /// 复用安装包内已有的 `spectrum_bundled.json.gz` / `rhyme_bundled.json.gz`，
  /// 在首次校验时合并为带可选 `spectrum`、`rhyme_groups` 字段的 FFI 数据包。
  Future<String> _loadPackJson() async {
    final override = _datapackJsonOverride;
    if (override != null) {
      return override;
    }
    try {
      final base = _asJsonMap(
        jsonDecode(await _assetBundle.loadString(_datapackAsset)),
        _datapackAsset,
      );
      final spectrum = await _loadGzMap(_spectrumAsset);
      final ciRhymeGroups = spectrum.remove('ci_rhyme_groups');
      final rhyme = await _loadGzMap(_rhymeAsset);
      final groups = rhyme['groups'];
      if (groups is! List) {
        throw const FfiValidationException(
          code: 'INVALID_DATAPACK',
          message: '内置韵表缺少 groups 列表。',
        );
      }
      final pack = Map<String, dynamic>.from(base);
      final rhymeGroups = <Object?>[
        ...groups,
        if (ciRhymeGroups is List) ...ciRhymeGroups,
      ];
      pack['spectrum'] = spectrum;
      pack['rhyme_groups'] = rhymeGroups;
      return jsonEncode(pack);
    } on FfiValidationException {
      rethrow;
    } catch (error) {
      throw FfiValidationException(
        code: 'INVALID_DATAPACK',
        message: '内置校验数据加载失败：$error',
      );
    }
  }

  Future<Map<String, dynamic>> _loadGzMap(String assetPath) async {
    final data = await _assetBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final decoded = jsonDecode(utf8.decode(gzip.decode(bytes)));
    return _asJsonMap(decoded, assetPath);
  }

  Map<String, dynamic> _asJsonMap(Object? decoded, String source) {
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw FfiValidationException(
      code: 'INVALID_DATAPACK',
      message: '$source 顶层必须是 JSON 对象。',
    );
  }

  @override
  void dispose() {
    final pack = _pack;
    final bindings = _bindings;
    if (pack != null && bindings != null) {
      _count('metre_pack_destroy');
      bindings.packDestroy(pack);
    }
    _pack = null;
    _initialized = false;
  }
}
