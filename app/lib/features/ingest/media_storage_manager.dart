import 'dart:io';

import '../../core/logging/app_logger.dart';

/// Metadata for an already-downloaded source video found in app cache.
class CachedSourceInfo {
  const CachedSourceInfo({
    required this.path,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String path;
  final int sizeBytes;
  final DateTime modifiedAt;
}

/// Metadata for a saved vertical reel rendered on device.
class SavedReelInfo {
  const SavedReelInfo({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
}

/// Abstract interface for inspecting cached source videos and auto-pruning
/// temporary/stale files while preserving rendered reels (`reel_*.mp4`).
abstract class MediaStorageManager {
  Future<CachedSourceInfo?> findCachedSource({
    required String mediaDir,
    required String videoId,
  });

  Future<void> deleteSourceFiles({
    required String mediaDir,
    required String videoId,
  });

  Future<List<SavedReelInfo>> listSavedReels({required String mediaDir});

  Future<void> deleteSavedReel(String path);

  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 2,
    Duration maxAge = const Duration(hours: 24),
  });
}

/// Device filesystem implementation for `<appDocs>/clipforge_media`.
class DeviceMediaStorageManager implements MediaStorageManager {
  const DeviceMediaStorageManager();

  @override
  Future<CachedSourceInfo?> findCachedSource({
    required String mediaDir,
    required String videoId,
  }) async {
    final file = File('$mediaDir/$videoId.mp4');
    if (!file.existsSync()) {
      return null;
    }
    final size = file.lengthSync();
    if (size <= 0) {
      return null;
    }
    final stat = file.statSync();
    return CachedSourceInfo(
      path: file.path,
      sizeBytes: size,
      modifiedAt: stat.modified,
    );
  }

  @override
  Future<void> deleteSourceFiles({
    required String mediaDir,
    required String videoId,
  }) async {
    for (final path in [
      '$mediaDir/$videoId.mp4',
      '$mediaDir/$videoId.mp4.part',
    ]) {
      final f = File(path);
      if (f.existsSync()) {
        f.deleteSync();
      }
    }
  }

  @override
  Future<List<SavedReelInfo>> listSavedReels({required String mediaDir}) async {
    final dir = Directory(mediaDir);
    if (!dir.existsSync()) {
      return const [];
    }
    final reels = <SavedReelInfo>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final name = _basename(entity.path);
      if (name.startsWith('reel_') &&
          name.endsWith('.mp4') &&
          !name.endsWith('.part.mp4')) {
        final stat = entity.statSync();
        if (stat.size > 0) {
          reels.add(
            SavedReelInfo(
              path: entity.path,
              name: name,
              sizeBytes: stat.size,
              modifiedAt: stat.modified,
            ),
          );
        }
      }
    }
    reels.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return reels;
  }

  @override
  Future<void> deleteSavedReel(String path) async {
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  @override
  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 2,
    Duration maxAge = const Duration(hours: 24),
  }) async {
    final dir = Directory(mediaDir);
    if (!dir.existsSync()) {
      return 0;
    }

    final now = DateTime.now();
    final keepFileName = keepVideoId != null ? '$keepVideoId.mp4' : null;
    final keepPartName = keepVideoId != null ? '$keepVideoId.mp4.part' : null;

    final entries = dir.listSync(followLinks: false);
    final sourceVideos = <({File file, DateTime modified})>[];
    var deletedCount = 0;

    for (final entity in entries) {
      if (entity is! File) {
        continue;
      }
      final name = _basename(entity.path);

      // Clean up orphaned ASS subtitle / render scratch files first
      // (a render `.part.mp4` also starts with `reel_` and ends with `.mp4`).
      if (name.endsWith('.captions.ass') || name.endsWith('.part.mp4')) {
        _tryDeleteSync(entity);
        deletedCount++;
        continue;
      }

      // Never delete rendered or exported reels (`reel_*.mp4`).
      if (name.startsWith('reel_') && name.endsWith('.mp4')) {
        continue;
      }

      if (name.endsWith('.mp4.part')) {
        if (name == keepPartName) {
          continue;
        }
        final stat = entity.statSync();
        if (now.difference(stat.modified) > maxAge) {
          _tryDeleteSync(entity);
          deletedCount++;
        }
        continue;
      }

      if (name.endsWith('.mp4')) {
        if (name == keepFileName) {
          continue;
        }
        final stat = entity.statSync();
        if (now.difference(stat.modified) > maxAge) {
          _tryDeleteSync(entity);
          deletedCount++;
        } else {
          sourceVideos.add((file: entity, modified: stat.modified));
        }
      }
    }

    // Enforce LRU cap for non-active cached source videos.
    final allowedOthers = keepFileName != null
        ? (maxCachedSources - 1).clamp(0, maxCachedSources)
        : maxCachedSources;
    if (sourceVideos.length > allowedOthers) {
      sourceVideos.sort((a, b) => b.modified.compareTo(a.modified));
      for (final stale in sourceVideos.skip(allowedOthers)) {
        _tryDeleteSync(stale.file);
        deletedCount++;
      }
    }

    if (deletedCount > 0) {
      AppLogger.info(
        'MediaStorage',
        'Pruned $deletedCount old/temporary file(s) from $mediaDir (kept reels & active source).',
      );
    }
    return deletedCount;
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  static void _tryDeleteSync(File file) {
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (e) {
      AppLogger.warn('MediaStorage', 'Failed deleting ${file.path}', e);
    }
  }
}
