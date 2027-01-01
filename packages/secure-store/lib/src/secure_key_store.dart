/// 平台安全存储后端信息，不包含任何密钥材料。
class SecureStoreBackendInfo {
  const SecureStoreBackendInfo({
    required this.backendId,
    required this.displayName,
    required this.platform,
    required this.isAvailable,
    this.details = '',
  });

  final String backendId;
  final String displayName;
  final String platform;
  final bool isAvailable;
  final String details;

  @override
  String toString() {
    return 'SecureStoreBackendInfo(backendId: $backendId, '
        'platform: $platform, available: $isAvailable)';
  }
}

/// 安全存储调用失败。异常文本只允许包含操作名与固定说明，不得包含密钥。
class SecureStoreException implements Exception {
  const SecureStoreException({
    required this.operation,
    required this.message,
  });

  final String operation;
  final String message;

  @override
  String toString() => 'SecureStoreException($operation): $message';
}

class SecureStoreUnavailableException extends SecureStoreException {
  const SecureStoreUnavailableException({String operation = 'open'})
      : super(
          operation: operation,
          message: '系统安全存储不可用，已失败关闭且未写入任何明文替代位置。',
        );
}

class SecureStoreOperationException extends SecureStoreException {
  const SecureStoreOperationException({required String operation})
      : super(
          operation: operation,
          message: '系统安全存储操作失败，未回显任何密钥材料。',
        );
}

/// 平台安全存储抽象。
///
/// 该接口刻意不提供公开的 `read()`。调用方只能通过 [verify] 做受控校验，
/// 或通过 [redact]/[containsSecret] 在存储实现内部使用密钥进行脱敏。
/// 明文密钥不得进入 UI、日志、异常、导出或同步数据。
abstract interface class SecureKeyStore {
  Future<void> write(String secret);

  Future<void> delete();

  Future<bool> exists();

  Future<String?> fingerprint();

  Future<SecureStoreBackendInfo> backendInfo();

  /// 仅供内部验证使用；回调只能返回布尔结果，不得记录或转存密钥。
  Future<bool> verify(bool Function(String secret) validator);

  Future<String> redact(String text);

  Future<bool> containsSecret(String text);
}
