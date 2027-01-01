import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

enum ShareOutcome { shared, dismissed, fallbackClipboard }

class ShareServiceException implements Exception {
  const ShareServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class ShareService {
  Future<ShareOutcome> shareText({
    required String text,
    required String subject,
  });
}

/// 降级实现：将导出文本写入系统剪贴板。
class ClipboardShareService implements ShareService {
  @override
  Future<ShareOutcome> shareText({
    required String text,
    required String subject,
  }) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return ShareOutcome.fallbackClipboard;
    } catch (_) {
      throw const ShareServiceException('无法写入系统剪贴板，请检查权限后重试。');
    }
  }
}

/// 默认真实实现：调用平台分享面板；取消返回 dismissed，不可用或失败时回退剪贴板。
class PluginShareService implements ShareService {
  PluginShareService({
    Future<ShareResult> Function(ShareParams params)? shareAction,
    ShareService? fallback,
  }) : _shareAction =
           shareAction ?? ((params) => SharePlus.instance.share(params)),
       _fallback = fallback ?? ClipboardShareService();

  final Future<ShareResult> Function(ShareParams params) _shareAction;
  final ShareService _fallback;

  @override
  Future<ShareOutcome> shareText({
    required String text,
    required String subject,
  }) async {
    try {
      final result = await _shareAction(
        ShareParams(text: text, subject: subject, title: subject),
      );
      switch (result.status) {
        case ShareResultStatus.success:
          return ShareOutcome.shared;
        case ShareResultStatus.dismissed:
          return ShareOutcome.dismissed;
        case ShareResultStatus.unavailable:
          return await _fallback.shareText(text: text, subject: subject);
      }
    } catch (_) {
      try {
        return await _fallback.shareText(text: text, subject: subject);
      } catch (fallbackError) {
        if (fallbackError is ShareServiceException) {
          rethrow;
        }
        throw const ShareServiceException('系统分享与剪贴板降级均失败，请稍后重试。');
      }
    }
  }
}

/// 仅用于测试或本地演示的记录实现。
class RecordingShareService implements ShareService {
  String? lastText;
  String? lastSubject;
  ShareOutcome outcome;
  bool shouldThrow;

  RecordingShareService({
    this.outcome = ShareOutcome.shared,
    this.shouldThrow = false,
  });

  @override
  Future<ShareOutcome> shareText({
    required String text,
    required String subject,
  }) async {
    if (shouldThrow) {
      throw const ShareServiceException('模拟分享失败');
    }
    lastText = text;
    lastSubject = subject;
    return outcome;
  }
}
