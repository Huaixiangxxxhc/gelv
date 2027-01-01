import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

class PickedTextFile {
  const PickedTextFile({
    required this.name,
    required this.path,
    required this.content,
  });

  final String name;
  final String path;
  final String content;
}

class FilePickerException implements Exception {
  const FilePickerException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class FilePickerService {
  /// 返回 null 表示用户取消选择。
  Future<PickedTextFile?> pickJsonFile();

  /// 返回 false 表示用户取消保存；权限或 IO 失败抛出 [FilePickerException]。
  Future<bool> saveTextFile({
    required String suggestedName,
    required String contents,
  });
}

class FileSelectorPickerService implements FilePickerService {
  const FileSelectorPickerService();

  static const XTypeGroup _jsonTypeGroup = XTypeGroup(
    label: 'JSON',
    extensions: ['json'],
    mimeTypes: ['application/json'],
    uniformTypeIdentifiers: ['public.json'],
    webWildCards: ['.json', 'application/json'],
  );

  @override
  Future<PickedTextFile?> pickJsonFile() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [_jsonTypeGroup],
        confirmButtonText: '选择 JSON 文件',
      );
      if (file == null) {
        return null;
      }
      final content = await file.readAsString();
      return PickedTextFile(name: file.name, path: file.path, content: content);
    } catch (_) {
      throw const FilePickerException('无法读取所选文件：权限被拒绝或文件已损坏。');
    }
  }

  @override
  Future<bool> saveTextFile({
    required String suggestedName,
    required String contents,
  }) async {
    try {
      final location = await getSaveLocation(
        acceptedTypeGroups: const [_jsonTypeGroup],
        suggestedName: suggestedName,
        confirmButtonText: '保存 JSON 文件',
      );
      if (location == null) {
        return false;
      }
      final data = Uint8List.fromList(utf8.encode(contents));
      final file = XFile.fromData(
        data,
        mimeType: 'application/json',
        name: suggestedName,
      );
      await file.saveTo(location.path);
      return true;
    } catch (_) {
      throw const FilePickerException('导出文件保存失败：权限被拒绝或目标位置不可写。');
    }
  }
}
