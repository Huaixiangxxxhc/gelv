import 'package:flutter/services.dart';

import '../core/adapter_exceptions.dart';
import '../core/engine_examples.dart';
import '../core/mock_runtime_guard.dart';
import '../core/validation_adapter.dart';
import '../models/validation_report.dart';

export '../core/engine_examples.dart' show EngineSnapshotExample;

class MockAdapterException extends AdapterException {
  const MockAdapterException(String message)
    : super(message, code: 'MOCK_ADAPTER');
}

class MockSnapshotNotFoundException extends AdapterException {
  const MockSnapshotNotFoundException(String message)
    : super(message, code: 'MOCK_NO_MATCH', isNotFound: true);
}

class MockValidationAdapter implements ValidationAdapter {
  static const String kMockSentinel = 'GELV_MOCK_SENTINEL_7f3c';

  MockValidationAdapter({AssetBundle? assetBundle})
    : _assetBundle = assetBundle ?? rootBundle {
    MockRuntimeGuard.assertAllowed('MockValidationAdapter');
  }

  final AssetBundle _assetBundle;
  final Map<EngineSnapshotExample, ValidationReport> _cache = {};

  @override
  bool get isMock => true;

  @override
  String debugLabel() => kMockSentinel;

  Future<ValidationReport> _loadSnapshot(EngineSnapshotExample example) async {
    final cached = _cache[example];
    if (cached != null) {
      return cached;
    }
    final raw = await _assetBundle.loadString(example.assetPath);
    final report = parseValidationReport(raw);
    _cache[example] = report;
    return report;
  }

  Future<String> loadSnapshotText(EngineSnapshotExample example) async {
    return (await _loadSnapshot(example)).input.text;
  }

  @override
  Future<String> loadExampleText(EngineSnapshotExample example) {
    return loadSnapshotText(example);
  }

  @override
  Future<ValidationReport> validate({
    required String text,
    required ValidationProfile profile,
    Genre genre = Genre.auto,
    bool simulateDelay = false,
    bool simulateFailure = false,
  }) async {
    if (text.trim().isEmpty) {
      throw const FormatException('请输入需要校验的诗文');
    }
    if (simulateDelay) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    if (simulateFailure) {
      throw const MockAdapterException('模拟校验失败：请关闭“模拟失败”后重试。');
    }

    final normalizedInput = normalizeValidationText(text);
    for (final example in EngineSnapshotExample.values) {
      final snapshot = await _loadSnapshot(example);
      if (normalizeValidationText(snapshot.input.text) == normalizedInput) {
        final report = snapshot.copyWith(profile: profile);
        if (genre != Genre.auto && report.recognized?.genre != genre) {
          continue;
        }
        return report;
      }
    }

    throw const MockSnapshotNotFoundException('当前输入未匹配到已内置的校验快照，无法给出合律结论。');
  }

  @override
  void dispose() {
    _cache.clear();
  }
}

final RegExp _ignoredForSnapshotMatching = RegExp(
  r'[\s\u3000，。！？；：、,.!?;:（）()\[\]【】《》〈〉“”‘’\x27\x22—…·]',
);

String normalizeValidationText(String input) {
  return input.replaceAll(_ignoredForSnapshotMatching, '');
}
