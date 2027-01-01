import 'dart:ffi';
import 'dart:typed_data';

import 'secret_fingerprint.dart';
import 'secret_redactor.dart';
import 'secure_key_store.dart';

const int _credTypeGeneric = 1;
const int _credPersistLocalMachine = 2;
const int _heapZeroMemory = 0x00000008;
const int _errorNotFound = 1168;
const String _targetPrefix = 'gelv.secure_store:';
const int _maxCredentialBlobSize = 2560;

final class _FileTime extends Struct {
  @Uint32()
  external int lowDateTime;

  @Uint32()
  external int highDateTime;
}

final class _CredentialW extends Struct {
  @Uint32()
  external int flags;

  @Uint32()
  external int type;

  external Pointer<Uint16> targetName;

  external Pointer<Uint16> comment;

  external _FileTime lastWritten;

  @Uint32()
  external int credentialBlobSize;

  external Pointer<Uint8> credentialBlob;

  @Uint32()
  external int persist;

  @Uint32()
  external int attributeCount;

  external Pointer<Void> attributes;

  external Pointer<Uint16> targetAlias;

  external Pointer<Uint16> userName;
}

typedef _CredWriteWNative = Int32 Function(
  Pointer<_CredentialW>,
  Uint32,
);
typedef _CredWriteWDart = int Function(Pointer<_CredentialW>, int);

typedef _CredReadWNative = Int32 Function(
  Pointer<Uint16>,
  Uint32,
  Uint32,
  Pointer<Pointer<_CredentialW>>,
);
typedef _CredReadWDart = int Function(
  Pointer<Uint16>,
  int,
  int,
  Pointer<Pointer<_CredentialW>>,
);

typedef _CredDeleteWNative = Int32 Function(
  Pointer<Uint16>,
  Uint32,
  Uint32,
);
typedef _CredDeleteWDart = int Function(Pointer<Uint16>, int, int);

typedef _CredFreeNative = Void Function(Pointer<Void>);
typedef _CredFreeDart = void Function(Pointer<Void>);

typedef _GetProcessHeapNative = Pointer<Void> Function();
typedef _GetProcessHeapDart = Pointer<Void> Function();

typedef _HeapAllocNative = Pointer<Void> Function(
  Pointer<Void>,
  Uint32,
  Size,
);
typedef _HeapAllocDart = Pointer<Void> Function(Pointer<Void>, int, int);

typedef _HeapFreeNative = Int32 Function(
  Pointer<Void>,
  Uint32,
  Pointer<Void>,
);
typedef _HeapFreeDart = int Function(Pointer<Void>, int, Pointer<Void>);

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

class _WindowsCredentialNative {
  _WindowsCredentialNative._({
    required this.credWrite,
    required this.credRead,
    required this.credDelete,
    required this.credFree,
    required this.heap,
    required this.heapAlloc,
    required this.heapFree,
    required this.getLastError,
  });

  factory _WindowsCredentialNative.open() {
    final advapi = DynamicLibrary.open('advapi32.dll');
    final kernel = DynamicLibrary.open('kernel32.dll');
    return _WindowsCredentialNative._(
      credWrite: advapi.lookupFunction<_CredWriteWNative, _CredWriteWDart>(
        'CredWriteW',
      ),
      credRead: advapi.lookupFunction<_CredReadWNative, _CredReadWDart>(
        'CredReadW',
      ),
      credDelete: advapi.lookupFunction<_CredDeleteWNative, _CredDeleteWDart>(
        'CredDeleteW',
      ),
      credFree: advapi.lookupFunction<_CredFreeNative, _CredFreeDart>(
        'CredFree',
      ),
      heap: kernel.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
        'GetProcessHeap',
      )(),
      heapAlloc: kernel.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
        'HeapAlloc',
      ),
      heapFree: kernel.lookupFunction<_HeapFreeNative, _HeapFreeDart>(
        'HeapFree',
      ),
      getLastError:
          kernel.lookupFunction<_GetLastErrorNative, _GetLastErrorDart>(
        'GetLastError',
      ),
    );
  }

  final _CredWriteWDart credWrite;
  final _CredReadWDart credRead;
  final _CredDeleteWDart credDelete;
  final _CredFreeDart credFree;
  final Pointer<Void> heap;
  final _HeapAllocDart heapAlloc;
  final _HeapFreeDart heapFree;
  final _GetLastErrorDart getLastError;

  Pointer<Uint8> allocate(int bytes) {
    final pointer = heapAlloc(heap, _heapZeroMemory, bytes);
    if (pointer.address == 0) {
      throw StateError('heap allocation failed');
    }
    return pointer.cast<Uint8>();
  }

  void free(Pointer<Uint8> pointer) {
    heapFree(heap, 0, pointer.cast<Void>());
  }
}

class WindowsCredentialSecureStore implements SecureKeyStore {
  factory WindowsCredentialSecureStore({
    String keyId = 'gelv.byok.api_key.v1',
  }) {
    try {
      return WindowsCredentialSecureStore._(
        keyId: keyId,
        native: _WindowsCredentialNative.open(),
      );
    } catch (_) {
      throw const SecureStoreUnavailableException(operation: 'open');
    }
  }

  WindowsCredentialSecureStore._({
    required this.keyId,
    required _WindowsCredentialNative native,
  }) : _native = native;

  final String keyId;
  final _WindowsCredentialNative _native;

  String get _targetName => '$_targetPrefix$keyId';

  @override
  Future<void> write(String secret) async {
    if (secret.trim().isEmpty) {
      throw ArgumentError('密钥不能为空');
    }
    final bytes = _utf16LeBytes(secret);
    if (bytes.length > _maxCredentialBlobSize) {
      throw const SecureStoreOperationException(operation: 'write');
    }
    _runNative('write', () {
      final target = _allocateUtf16(_targetName);
      final blob = _native.allocate(bytes.length);
      final credentialPointer =
          _native.allocate(sizeOf<_CredentialW>()).cast<_CredentialW>();
      try {
        blob.asTypedList(bytes.length).setAll(0, bytes);
        credentialPointer.ref
          ..flags = 0
          ..type = _credTypeGeneric
          ..targetName = target
          ..comment = nullptr
          ..credentialBlobSize = bytes.length
          ..credentialBlob = blob
          ..persist = _credPersistLocalMachine
          ..attributeCount = 0
          ..attributes = nullptr
          ..targetAlias = nullptr
          ..userName = nullptr;
        if (_native.credWrite(credentialPointer, 0) == 0) {
          throw const _WindowsNativeFailure();
        }
      } finally {
        _native.free(credentialPointer.cast<Uint8>());
        _native.free(blob);
        _native.free(target.cast<Uint8>());
      }
    });
  }

  @override
  Future<void> delete() async {
    _runNative('delete', () {
      final target = _allocateUtf16(_targetName);
      try {
        if (_native.credDelete(target, _credTypeGeneric, 0) == 0 &&
            _native.getLastError() != _errorNotFound) {
          throw const _WindowsNativeFailure();
        }
      } finally {
        _native.free(target.cast<Uint8>());
      }
    });
  }

  @override
  Future<bool> exists() async {
    return _runNative('exists', () {
      return _readSecret() != null;
    });
  }

  @override
  Future<String?> fingerprint() async {
    final secret = await _readForOperation('fingerprint');
    if (secret == null || secret.isEmpty) {
      return null;
    }
    return SecretFingerprint.sha256Prefix(secret);
  }

  @override
  Future<SecureStoreBackendInfo> backendInfo() async {
    return const SecureStoreBackendInfo(
      backendId: 'windows_credential_manager',
      displayName: 'Windows Credential Manager',
      platform: 'windows',
      isAvailable: true,
      details:
          'Generic credential, local-machine persistence, namespaced target',
    );
  }

  @override
  Future<bool> verify(bool Function(String secret) validator) async {
    final secret = await _readForOperation('verify');
    if (secret == null || secret.isEmpty) {
      return false;
    }
    try {
      return validator(secret);
    } catch (_) {
      throw const SecureStoreOperationException(operation: 'verify');
    }
  }

  @override
  Future<String> redact(String text) async {
    final secret = await _readForOperation('redact');
    if (secret == null || secret.isEmpty) {
      return text;
    }
    return const SecretRedactor().redact(text, [secret]);
  }

  @override
  Future<bool> containsSecret(String text) async {
    final secret = await _readForOperation('containsSecret');
    if (secret == null || secret.isEmpty) {
      return false;
    }
    return const SecretRedactor().containsSecret(text, [secret]);
  }

  Future<String?> _readForOperation(String operation) async {
    return _runNative(operation, _readSecret);
  }

  String? _readSecret() {
    final target = _allocateUtf16(_targetName);
    final output = _native
        .allocate(sizeOf<Pointer<_CredentialW>>())
        .cast<Pointer<_CredentialW>>();
    output.value = nullptr;
    try {
      if (_native.credRead(target, _credTypeGeneric, 0, output) == 0) {
        if (_native.getLastError() == _errorNotFound) {
          return null;
        }
        throw const _WindowsNativeFailure();
      }
      final credentialPointer = output.value;
      if (credentialPointer == nullptr) {
        return null;
      }
      try {
        final credential = credentialPointer.ref;
        if (credential.credentialBlob == nullptr ||
            credential.credentialBlobSize == 0) {
          return '';
        }
        if (credential.credentialBlobSize.isOdd) {
          throw const _WindowsNativeFailure();
        }
        final bytes = credential.credentialBlob.asTypedList(
          credential.credentialBlobSize,
        );
        return _decodeUtf16Le(bytes);
      } finally {
        _native.credFree(credentialPointer.cast<Void>());
      }
    } finally {
      _native.free(output.cast<Uint8>());
      _native.free(target.cast<Uint8>());
    }
  }

  Pointer<Uint16> _allocateUtf16(String value) {
    final units = value.codeUnits;
    final pointer = _native.allocate((units.length + 1) * 2).cast<Uint16>();
    final data = pointer.asTypedList(units.length + 1);
    data.setAll(0, units);
    data[units.length] = 0;
    return pointer;
  }

  T _runNative<T>(String operation, T Function() action) {
    try {
      return action();
    } on _WindowsNativeFailure {
      throw SecureStoreOperationException(operation: operation);
    } on ArgumentError {
      rethrow;
    } catch (_) {
      throw SecureStoreOperationException(operation: operation);
    }
  }

  @override
  String toString() {
    return 'WindowsCredentialSecureStore(target: $_targetPrefix, '
        'secret: [REDACTED])';
  }
}

class _WindowsNativeFailure implements Exception {
  const _WindowsNativeFailure();
}

Uint8List _utf16LeBytes(String value) {
  final units = value.codeUnits;
  final bytes = Uint8List(units.length * 2);
  for (var index = 0; index < units.length; index++) {
    final unit = units[index];
    bytes[index * 2] = unit & 0xFF;
    bytes[index * 2 + 1] = (unit >> 8) & 0xFF;
  }
  return bytes;
}

String _decodeUtf16Le(Uint8List bytes) {
  final units = <int>[];
  for (var index = 0; index < bytes.length; index += 2) {
    units.add(bytes[index] | (bytes[index + 1] << 8));
  }
  return String.fromCharCodes(units);
}
