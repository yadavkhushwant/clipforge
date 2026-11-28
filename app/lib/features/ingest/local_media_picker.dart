import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// Metadata for a user-picked local media or caption file.
class PickedLocalFile {
  const PickedLocalFile({
    required this.path,
    required this.name,
  });

  final String path;
  final String name;
}

/// Abstract interface for picking local video and caption files on device.
abstract class LocalMediaPicker {
  Future<PickedLocalFile?> pickVideoFile();

  Future<PickedLocalFile?> pickSubtitleFile();

  Future<int?> fileLengthIfExists(String path);

  Future<String> readTextFile(String path);
}

/// [LocalMediaPicker] backed by `file_picker`.
class FilePickerLocalMediaPicker implements LocalMediaPicker {
  const FilePickerLocalMediaPicker();

  @override
  Future<PickedLocalFile?> pickVideoFile() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select source video (.mp4)',
      type: FileType.video,
    );
    final path = picked?.path;
    if (picked == null || path == null || path.isEmpty) {
      return null;
    }
    return PickedLocalFile(path: path, name: picked.name);
  }

  @override
  Future<PickedLocalFile?> pickSubtitleFile() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select captions file (.srt or .vtt)',
      type: FileType.any,
    );
    final path = picked?.path;
    if (picked == null || path == null || path.isEmpty) {
      return null;
    }
    return PickedLocalFile(path: path, name: picked.name);
  }

  @override
  Future<int?> fileLengthIfExists(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      return null;
    }
    return file.length();
  }

  @override
  Future<String> readTextFile(String path) => File(path).readAsString();
}
