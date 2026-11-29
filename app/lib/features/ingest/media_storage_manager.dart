import 'dart:convert';
import 'dart:io';

import '../../core/logging/app_logger.dart';

/// Metadata persisted beside cached/exported media (`project_<videoId>.json`).
class ProjectMetadata {
  const ProjectMetadata({
    required this.videoId,
    required this.title,
    required this.channelName,
    this.durationSeconds = 0,
    this.sourceType = 'youtube',
    required this.updatedAt,
  });

  final String videoId;
  final String title;
  final String channelName;
  final int durationSeconds;
  final String sourceType;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'video_id': videoId,
    'title': title,
    'channel_name': channelName,
    'duration_seconds': durationSeconds,
    'source_type': sourceType,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory ProjectMetadata.fromJson(Map<String, dynamic> json) {
    return ProjectMetadata(
      videoId: (json['video_id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      channelName: (json['channel_name'] as String? ?? '').trim(),
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 0,
      sourceType: (json['source_type'] as String? ?? 'youtube').trim(),
      updatedAt:
          DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Metadata for an already-downloaded source video found in app cache.
class CachedSourceInfo {
  const CachedSourceInfo({
    required this.path,
    required this.sizeBytes,
    required this.modifiedAt,
    this.videoId = '',
    this.fileName = '',
    this.title = '',
    this.channelName = '',
    this.isPartial = false,
  });

  final String path;
  final int sizeBytes;
  final DateTime modifiedAt;
  final String videoId;
  final String fileName;
  final String title;
  final String channelName;
  final bool isPartial;
}

/// Metadata for a saved vertical reel rendered on device.
class SavedReelInfo {
  const SavedReelInfo({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    this.videoId = '',
  });

  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final String videoId;
}

/// Exported reels grouped by their imported source video (project).
class VideoProjectGroup {
  const VideoProjectGroup({
    required this.videoId,
    required this.title,
    required this.channelName,
    required this.reels,
    required this.totalSizeBytes,
    required this.latestModifiedAt,
  });

  final String videoId;
  final String title;
  final String channelName;
  final List<SavedReelInfo> reels;
  final int totalSizeBytes;
  final DateTime latestModifiedAt;
}

/// Extracts the `<videoId>` from filenames like `reel_<videoId>_5_25[_c1].mp4`.
String extractVideoIdFromReelName(String fileName) {
  final m = RegExp(r'^reel_(.+?)_\d+_\d+(?:_c\d+)?\.mp4$').firstMatch(fileName);
  if (m != null) {
    return m.group(1) ?? 'other';
  }
  return 'other';
}

/// Abstract interface for inspecting cached source videos, grouping reels by
/// project, and pruning temporary files while preserving rendered reels.
abstract class MediaStorageManager {
  Future<CachedSourceInfo?> findCachedSource({
    required String mediaDir,
    required String videoId,
  });

  Future<List<CachedSourceInfo>> listCachedSources({required String mediaDir});

  Future<void> deleteCachedSourceFile(String path);

  Future<int> clearAllCachedSources({required String mediaDir});

  Future<void> deleteSourceFiles({
    required String mediaDir,
    required String videoId,
  });

  Future<void> saveProjectMetadata({
    required String mediaDir,
    required ProjectMetadata metadata,
  });

  Future<List<SavedReelInfo>> listSavedReels({required String mediaDir});

  Future<List<VideoProjectGroup>> listVideoProjects({required String mediaDir});

  Future<void> deleteSavedReel(String path);

  Future<int> deleteAllSavedReels({required String mediaDir});

  Future<void> deleteProject({
    required String mediaDir,
    required String videoId,
  });

  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 1,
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
  Future<void> saveProjectMetadata({
    required String mediaDir,
    required ProjectMetadata metadata,
  }) async {
    if (metadata.videoId.trim().isEmpty) {
      return;
    }
    try {
      final dir = Directory(mediaDir);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final file = File('$mediaDir/project_${metadata.videoId}.json');
      file.writeAsStringSync(jsonEncode(metadata.toJson()));
    } catch (e) {
      AppLogger.warn('MediaStorage', 'Failed saving project metadata', e);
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
              videoId: extractVideoIdFromReelName(name),
            ),
          );
        }
      }
    }
    reels.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return reels;
  }

  @override
  Future<List<CachedSourceInfo>> listCachedSources({
    required String mediaDir,
  }) async {
    final dir = Directory(mediaDir);
    if (!dir.existsSync()) {
      return const [];
    }
    final metaById = _loadProjectMetaMap(dir);
    final items = <CachedSourceInfo>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final name = _basename(entity.path);
      final isReel = name.startsWith('reel_') && name.endsWith('.mp4');
      final isRenderTmp = name.endsWith('.part.mp4');
      if (isReel || isRenderTmp) {
        continue;
      }
      final isFullMp4 = name.endsWith('.mp4');
      final isPart = name.endsWith('.mp4.part');
      if (!isFullMp4 && !isPart) {
        continue;
      }
      final stat = entity.statSync();
      if (stat.size <= 0) {
        continue;
      }
      final videoId = isPart
          ? name.substring(0, name.length - '.mp4.part'.length)
          : name.substring(0, name.length - '.mp4'.length);
      final meta = metaById[videoId];
      items.add(
        CachedSourceInfo(
          path: entity.path,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
          videoId: videoId,
          fileName: name,
          title: meta?.title ?? '',
          channelName: meta?.channelName ?? '',
          isPartial: isPart,
        ),
      );
    }
    items.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return items;
  }

  @override
  Future<void> deleteCachedSourceFile(String path) async {
    _tryDeleteSync(File(path));
    if (path.endsWith('.mp4')) {
      _tryDeleteSync(File('$path.part'));
      for (var i = 0; i < 8; i++) {
        _tryDeleteSync(File('$path.part.$i'));
      }
    }
  }

  @override
  Future<int> clearAllCachedSources({required String mediaDir}) async {
    final dir = Directory(mediaDir);
    if (!dir.existsSync()) {
      return 0;
    }
    final sources = await listCachedSources(mediaDir: mediaDir);
    var deleted = 0;
    for (final source in sources) {
      await deleteCachedSourceFile(source.path);
      deleted++;
    }
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is File) {
        final name = _basename(entity.path);
        if (name.endsWith('.captions.ass') || name.endsWith('.part.mp4')) {
          _tryDeleteSync(entity);
          deleted++;
        }
      }
    }
    return deleted;
  }

  Map<String, ProjectMetadata> _loadProjectMetaMap(Directory dir) {
    final metaById = <String, ProjectMetadata>{};
    if (!dir.existsSync()) {
      return metaById;
    }
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final name = _basename(entity.path);
      if (name.startsWith('project_') && name.endsWith('.json')) {
        try {
          final parsed = ProjectMetadata.fromJson(
            jsonDecode(entity.readAsStringSync()) as Map<String, dynamic>,
          );
          if (parsed.videoId.isNotEmpty) {
            metaById[parsed.videoId] = parsed;
          }
        } catch (_) {
          // Ignore corrupt sidecar files gracefully.
        }
      }
    }
    return metaById;
  }

  @override
  Future<List<VideoProjectGroup>> listVideoProjects({
    required String mediaDir,
  }) async {
    final reels = await listSavedReels(mediaDir: mediaDir);
    if (reels.isEmpty) {
      return const [];
    }

    final metaById = _loadProjectMetaMap(Directory(mediaDir));

    final grouped = <String, List<SavedReelInfo>>{};
    for (final reel in reels) {
      final key = reel.videoId.isNotEmpty
          ? reel.videoId
          : extractVideoIdFromReelName(reel.name);
      grouped.putIfAbsent(key, () => []).add(reel);
    }

    final projects = <VideoProjectGroup>[];
    for (final entry in grouped.entries) {
      final list = entry.value
        ..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      final meta = metaById[entry.key];
      final totalBytes = list.fold<int>(0, (sum, r) => sum + r.sizeBytes);
      projects.add(
        VideoProjectGroup(
          videoId: entry.key,
          title: (meta?.title.isNotEmpty == true)
              ? meta!.title
              : 'Video Project (${entry.key})',
          channelName: (meta?.channelName.isNotEmpty == true)
              ? meta!.channelName
              : 'Creator Credit Attached',
          reels: List<SavedReelInfo>.unmodifiable(list),
          totalSizeBytes: totalBytes,
          latestModifiedAt: list.first.modifiedAt,
        ),
      );
    }
    projects.sort((a, b) => b.latestModifiedAt.compareTo(a.latestModifiedAt));
    return projects;
  }

  @override
  Future<void> deleteSavedReel(String path) async {
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  @override
  Future<int> deleteAllSavedReels({required String mediaDir}) async {
    final reels = await listSavedReels(mediaDir: mediaDir);
    var deleted = 0;
    for (final reel in reels) {
      _tryDeleteSync(File(reel.path));
      deleted++;
    }
    return deleted;
  }

  @override
  Future<void> deleteProject({
    required String mediaDir,
    required String videoId,
  }) async {
    final reels = await listSavedReels(mediaDir: mediaDir);
    for (final reel in reels) {
      final id = reel.videoId.isNotEmpty
          ? reel.videoId
          : extractVideoIdFromReelName(reel.name);
      if (id == videoId) {
        _tryDeleteSync(File(reel.path));
      }
    }
    await deleteSourceFiles(mediaDir: mediaDir, videoId: videoId);
    _tryDeleteSync(File('$mediaDir/project_$videoId.json'));
  }

  @override
  Future<int> pruneOldSources({
    required String mediaDir,
    String? keepVideoId,
    int maxCachedSources = 1,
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

      if (name.endsWith('.captions.ass') || name.endsWith('.part.mp4')) {
        _tryDeleteSync(entity);
        deletedCount++;
        continue;
      }

      // Preserve rendered reels and project metadata sidecars.
      if ((name.startsWith('reel_') && name.endsWith('.mp4')) ||
          (name.startsWith('project_') && name.endsWith('.json'))) {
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
