import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../core/interfaces/youtube_source.dart';
import '../../../core/models/remote_config_dto.dart';
import '../../ingest/resumable_downloader.dart';
import 'device_capability_checker.dart';

enum SlmModelInstallState {
  notDownloaded,
  partiallyDownloaded,
  installed,
  incompatibleDevice,
}

class SlmModelStatus {
  const SlmModelStatus({
    required this.installState,
    required this.modelPath,
    required this.version,
    this.deviceRamMb,
    required this.minRamMb,
    this.checksumVerified = false,
    this.downloadedBytes = 0,
  });

  final SlmModelInstallState installState;
  final String modelPath;
  final String version;
  final int? deviceRamMb;
  final int minRamMb;
  final bool checksumVerified;
  final int downloadedBytes;

  bool get isRamCompatible => deviceRamMb == null || deviceRamMb! >= minRamMb;
}

class SlmModelException implements Exception {
  const SlmModelException(this.userMessage);

  final String userMessage;

  @override
  String toString() => 'SlmModelException: $userMessage';
}

/// Manages downloading, resuming, SHA-256 verification, capability gating,
/// and deletion of the GGUF model defined in `/v1/config`.
class SlmModelManager {
  SlmModelManager({
    required ResumableDownloader downloader,
    required DeviceCapabilityChecker capabilityChecker,
  }) : _downloader = downloader,
       _capabilityChecker = capabilityChecker;

  final ResumableDownloader _downloader;
  final DeviceCapabilityChecker _capabilityChecker;

  String resolveModelPath(String modelsDir, SlmModelConfigDto config) {
    final rawKey = config.id.trim().isNotEmpty
        ? '${config.id.trim()}-${config.version}'
        : config.version;
    final safeKey = rawKey.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return '$modelsDir/clipforge-slm-$safeKey.gguf';
  }

  Future<SlmModelStatus> inspectStatus({
    required SlmModelConfigDto config,
    required String modelsDir,
    bool verifySha256 = true,
  }) async {
    final modelPath = resolveModelPath(modelsDir, config);
    final ramMb = await _capabilityChecker.getTotalRamMb();
    final ramOk = ramMb == null || ramMb >= config.minRamMb;

    final file = File(modelPath);
    if (await file.exists()) {
      final size = await file.length();
      final sizeLooksComplete =
          config.sizeBytes <= 0 || size == config.sizeBytes;
      final verified = verifySha256
          ? await verifyChecksum(file, config.sha256)
          : sizeLooksComplete;
      if (!verified) {
        if (verifySha256) {
          await file.delete();
        }
      } else {
        return SlmModelStatus(
          installState: ramOk
              ? SlmModelInstallState.installed
              : SlmModelInstallState.incompatibleDevice,
          modelPath: modelPath,
          version: config.version,
          deviceRamMb: ramMb,
          minRamMb: config.minRamMb,
          checksumVerified: verifySha256 || sizeLooksComplete,
          downloadedBytes: size,
        );
      }
    }

    final partFile = File('$modelPath.part');
    var partBytes = await partFile.exists() ? await partFile.length() : 0;
    for (var i = 0; i < 8; i++) {
      final slice = File('$modelPath.part.$i');
      if (await slice.exists()) {
        partBytes += await slice.length();
      }
    }

    if (!ramOk) {
      return SlmModelStatus(
        installState: SlmModelInstallState.incompatibleDevice,
        modelPath: modelPath,
        version: config.version,
        deviceRamMb: ramMb,
        minRamMb: config.minRamMb,
        downloadedBytes: partBytes,
      );
    }

    return SlmModelStatus(
      installState: partBytes > 0
          ? SlmModelInstallState.partiallyDownloaded
          : SlmModelInstallState.notDownloaded,
      modelPath: modelPath,
      version: config.version,
      deviceRamMb: ramMb,
      minRamMb: config.minRamMb,
      downloadedBytes: partBytes,
    );
  }

  Stream<DownloadProgress> downloadModel({
    required SlmModelConfigDto config,
    required String modelsDir,
    IngestCancelToken? cancelToken,
  }) async* {
    final trimmedUrl = config.url.trim();
    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null || !uri.hasScheme || trimmedUrl.contains('example.com')) {
      throw const SlmModelException(
        'No GGUF model download URL is configured on your backend yet (still set to example.com). Update SLM_MODEL_URL on your backend/Render and tap Refresh Entitlement & Config.',
      );
    }

    final ramMb = await _capabilityChecker.getTotalRamMb();
    if (ramMb != null && ramMb < config.minRamMb) {
      throw SlmModelException(
        'This device has $ramMb MB RAM; Mode B GGUF requires at least ${config.minRamMb} MB.',
      );
    }

    final modelPath = resolveModelPath(modelsDir, config);
    final partFile = File('$modelPath.part');
    var existingPart = await partFile.exists() ? await partFile.length() : 0;
    for (var i = 0; i < 8; i++) {
      final slice = File('$modelPath.part.$i');
      if (await slice.exists()) {
        existingPart += await slice.length();
      }
    }
    final remainingBytes = (config.sizeBytes - existingPart).clamp(
      0,
      config.sizeBytes,
    );

    if (remainingBytes > 0) {
      final freeBytes = await _capabilityChecker.getFreeStorageBytes(modelsDir);
      final requiredWithHeadroom = (remainingBytes * 1.15).ceil();
      if (freeBytes != null && freeBytes < requiredWithHeadroom) {
        final needMb = (requiredWithHeadroom / (1024 * 1024)).ceil();
        final haveMb = (freeBytes / (1024 * 1024)).floor();
        throw SlmModelException(
          'Insufficient storage space: need ~$needMb MB free, only $haveMb MB available.',
        );
      }
    }

    DownloadProgress? lastProgress;
    await for (final progress in _downloader.download(
      url: uri,
      destinationPath: modelPath,
      expectedTotalBytes: config.sizeBytes > 0 ? config.sizeBytes : null,
      cancelToken: cancelToken,
    )) {
      lastProgress = progress;
      if (!progress.isComplete) {
        yield progress;
      }
    }

    if (lastProgress == null) {
      throw const SlmModelException('Model download did not complete.');
    }

    final file = File(modelPath);
    final verified = await verifyChecksum(file, config.sha256);
    if (!verified) {
      if (await file.exists()) {
        await file.delete();
      }
      throw const SlmModelException(
        'Downloaded GGUF model failed SHA-256 verification and was removed.',
      );
    }

    yield lastProgress;
  }

  Future<bool> verifyChecksum(File file, String expectedSha256) async {
    final trimmed = expectedSha256.trim().toLowerCase();
    if (trimmed.isEmpty || trimmed.contains('replace-with')) {
      return true;
    }
    if (!await file.exists()) {
      return false;
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() == trimmed;
  }

  Future<void> deleteModel({
    required SlmModelConfigDto config,
    required String modelsDir,
  }) async {
    final modelPath = resolveModelPath(modelsDir, config);
    final file = File(modelPath);
    final part = File('$modelPath.part');
    if (await file.exists()) {
      await file.delete();
    }
    if (await part.exists()) {
      await part.delete();
    }
    for (var i = 0; i < 8; i++) {
      final slice = File('$modelPath.part.$i');
      if (await slice.exists()) {
        await slice.delete();
      }
    }
  }
}
