import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/services/file_picker_service.dart';
import 'package:gelv_mobile/services/share_service.dart';
import 'package:share_plus/share_plus.dart';

class _RecordingFallback implements ShareService {
  int calls = 0;
  bool shouldThrow = false;

  @override
  Future<ShareOutcome> shareText({
    required String text,
    required String subject,
  }) async {
    calls += 1;
    if (shouldThrow) {
      throw const ShareServiceException('fallback failed');
    }
    return ShareOutcome.fallbackClipboard;
  }
}

void main() {
  test(
    'plugin share reports success and cancellation without fallback',
    () async {
      final fallback = _RecordingFallback();
      final shared = PluginShareService(
        shareAction: (_) async =>
            const ShareResult('ok', ShareResultStatus.success),
        fallback: fallback,
      );
      expect(
        await shared.shareText(text: 'text', subject: 'subject'),
        ShareOutcome.shared,
      );
      expect(fallback.calls, 0);

      final dismissed = PluginShareService(
        shareAction: (_) async =>
            const ShareResult('', ShareResultStatus.dismissed),
        fallback: fallback,
      );
      expect(
        await dismissed.shareText(text: 'text', subject: 'subject'),
        ShareOutcome.dismissed,
      );
      expect(fallback.calls, 0);
    },
  );

  test(
    'plugin unavailable or exception falls back to clipboard safely',
    () async {
      final fallback = _RecordingFallback();
      final unavailable = PluginShareService(
        shareAction: (_) async =>
            const ShareResult('unavailable', ShareResultStatus.unavailable),
        fallback: fallback,
      );
      expect(
        await unavailable.shareText(text: 'text', subject: 'subject'),
        ShareOutcome.fallbackClipboard,
      );
      expect(fallback.calls, 1);

      final throwing = PluginShareService(
        shareAction: (_) async => throw StateError('permission denied'),
        fallback: fallback,
      );
      expect(
        await throwing.shareText(text: 'text', subject: 'subject'),
        ShareOutcome.fallbackClipboard,
      );
      expect(fallback.calls, 2);

      final bothFail = PluginShareService(
        shareAction: (_) async => throw StateError('permission denied'),
        fallback: _RecordingFallback()..shouldThrow = true,
      );
      await expectLater(
        bothFail.shareText(text: 'text', subject: 'subject'),
        throwsA(isA<ShareServiceException>()),
      );
    },
  );

  test(
    'file selector wrapper converts plugin failure into a fixed exception',
    () async {
      const service = FileSelectorPickerService();
      await expectLater(
        service.pickJsonFile(),
        throwsA(isA<FilePickerException>()),
      );
      await expectLater(
        service.saveTextFile(suggestedName: 'test.json', contents: '{}'),
        throwsA(isA<FilePickerException>()),
      );
    },
  );
}
