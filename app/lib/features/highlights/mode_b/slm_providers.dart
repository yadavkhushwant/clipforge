import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/interfaces/slm_runtime.dart';
import '../../../core/interfaces/youtube_source.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/models/remote_config_dto.dart';
import '../../../core/providers/app_providers.dart';
import '../../ingest/resumable_downloader.dart';
import '../highlights_controller.dart';
import 'device_capability_checker.dart';
import 'llama_cpp_slm_runtime.dart';
import 'slm_detector.dart';
import 'slm_model_manager.dart';

final deviceCapabilityCheckerProvider = Provider<DeviceCapabilityChecker>(
  (ref) => const PlatformDeviceCapabilityChecker(),
);

final slmRuntimeProvider = Provider<SlmRuntime>((ref) {
  final runtime = LlamaCppSlmRuntime();
  ref.onDispose(() => unawaited(runtime.dispose()));
  return runtime;
});

typedef ModelsDirectoryResolver = Future<String> Function();

final slmModelsDirectoryProvider = Provider<ModelsDirectoryResolver>((ref) {
  return () async {
    final dir = await getApplicationSupportDirectory();
    return '${dir.path}/clipforge_models';
  };
});

final slmModelManagerProvider = Provider<SlmModelManager>((ref) {
  return SlmModelManager(
    downloader: ResumableDownloader(),
    capabilityChecker: ref.watch(deviceCapabilityCheckerProvider),
  );
});

final slmDetectorProvider = Provider<SlmDetector>((ref) {
  return SlmDetector(
    runtime: ref.watch(slmRuntimeProvider),
    modelManager: ref.watch(slmModelManagerProvider),
    readModelConfig: () async {
      final cached = ref.read(remoteConfigProvider).value;
      final config =
          cached?.data ?? (await ref.read(remoteConfigProvider.future))?.data;
      if (config == null) {
        return null;
      }
      final dlState = ref.read(slmModelDownloadControllerProvider);
      final selectedId = ref
          .read(userPreferencesProvider)
          .value
          ?.selectedSlmModelId;
      final preferred = (selectedId != null && selectedId.trim().isNotEmpty)
          ? selectedId
          : dlState.activeModelId;
      final resolved = config.resolveSlmModel(preferred);
      if (dlState.statusesById[resolved.effectiveId]?.installState ==
          SlmModelInstallState.installed) {
        return resolved;
      }
      for (final model in config.availableSlmModels) {
        if (dlState.statusesById[model.effectiveId]?.installState ==
            SlmModelInstallState.installed) {
          return model;
        }
      }
      return resolved;
    },
    resolveModelsDir: ref.watch(slmModelsDirectoryProvider),
    isSlmEntitled: () async {
      final cached = ref.read(entitlementProvider).value;
      if (cached != null) {
        return cached.data.limits.slmUnlocked;
      }
      final loaded = await ref.read(entitlementProvider.future);
      return loaded?.data.limits.slmUnlocked ?? false;
    },
    fallbackDetector: ref.read(algorithmicDetectorProvider),
  );
});

class SlmModelDownloadState {
  const SlmModelDownloadState({
    this.isLoading = false,
    this.isDownloading = false,
    this.activeModelId,
    this.downloadingModelId,
    this.statusesById = const {},
    this.progress,
    this.errorMessage,
  });

  final bool isLoading;
  final bool isDownloading;
  final String? activeModelId;
  final String? downloadingModelId;
  final Map<String, SlmModelStatus> statusesById;
  final DownloadProgress? progress;
  final String? errorMessage;

  SlmModelStatus? get status {
    if (activeModelId != null && statusesById.containsKey(activeModelId)) {
      return statusesById[activeModelId];
    }
    return statusesById.values.firstOrNull;
  }

  SlmModelDownloadState copyWith({
    bool? isLoading,
    bool? isDownloading,
    String? activeModelId,
    String? downloadingModelId,
    bool clearDownloadingModelId = false,
    Map<String, SlmModelStatus>? statusesById,
    DownloadProgress? progress,
    bool clearProgress = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SlmModelDownloadState(
      isLoading: isLoading ?? this.isLoading,
      isDownloading: isDownloading ?? this.isDownloading,
      activeModelId: activeModelId ?? this.activeModelId,
      downloadingModelId: clearDownloadingModelId
          ? null
          : (downloadingModelId ?? this.downloadingModelId),
      statusesById: statusesById ?? this.statusesById,
      progress: clearProgress ? null : (progress ?? this.progress),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class SlmModelDownloadController extends Notifier<SlmModelDownloadState> {
  IngestCancelToken? _cancelToken;
  StreamSubscription<DownloadProgress>? _sub;

  @override
  SlmModelDownloadState build() {
    ref.listen(remoteConfigProvider, (_, next) {
      if (next.hasValue) {
        unawaited(refreshStatus());
      }
    });
    ref.listen(userPreferencesProvider, (_, next) {
      if (next.hasValue) {
        final selected = next.value?.selectedSlmModelId;
        if (selected != null && selected.isNotEmpty) {
          state = state.copyWith(activeModelId: selected);
        }
      }
    });
    ref.onDispose(() {
      _cancelToken?.cancel();
      _sub?.cancel();
    });
    Future.microtask(refreshStatus);
    return const SlmModelDownloadState(isLoading: true);
  }

  Future<RemoteConfigDto?> _readRemoteConfig() async {
    final current = ref.read(remoteConfigProvider).value;
    if (current != null) {
      return current.data;
    }
    final loaded = await ref.read(remoteConfigProvider.future);
    return loaded?.data;
  }

  Future<void> refreshStatus({bool verifySha256 = true}) async {
    final remote = await _readRemoteConfig();
    if (!ref.mounted) {
      return;
    }
    if (remote == null) {
      state = state.copyWith(isLoading: false);
      return;
    }
    final modelsDir = await ref.read(slmModelsDirectoryProvider)();
    if (!ref.mounted) {
      return;
    }
    final manager = ref.read(slmModelManagerProvider);

    final statuses = <String, SlmModelStatus>{};
    for (final model in remote.availableSlmModels) {
      statuses[model.effectiveId] = await manager.inspectStatus(
        config: model,
        modelsDir: modelsDir,
        verifySha256: verifySha256,
      );
      if (!ref.mounted) {
        return;
      }
    }

    final preferredId = ref
        .read(userPreferencesProvider)
        .value
        ?.selectedSlmModelId;
    final active = remote.resolveSlmModel(preferredId).effectiveId;

    state = state.copyWith(
      isLoading: false,
      activeModelId: active,
      statusesById: statuses,
      clearError: true,
    );
  }

  Future<void> selectActiveModel(String modelId) async {
    await ref
        .read(userPreferencesProvider.notifier)
        .setSelectedSlmModelId(modelId);
    if (!ref.mounted) {
      return;
    }
    await ref.read(slmRuntimeProvider).dispose();
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(activeModelId: modelId, clearError: true);
  }

  Future<void> startOrResumeDownload([SlmModelConfigDto? target]) async {
    if (state.isDownloading) {
      return;
    }
    final remote = await _readRemoteConfig();
    if (remote == null) {
      state = state.copyWith(
        errorMessage: 'Sync remote config first to get GGUF model metadata.',
      );
      return;
    }

    final preferredId = ref
        .read(userPreferencesProvider)
        .value
        ?.selectedSlmModelId;
    final config = target ?? remote.resolveSlmModel(preferredId);
    final modelId = config.effectiveId;

    unawaited(_sub?.cancel());
    _cancelToken = IngestCancelToken();
    final modelsDir = await ref.read(slmModelsDirectoryProvider)();

    AppLogger.info(
      'SlmDownload',
      'Starting GGUF model download id=$modelId version=${config.version} url=${config.url}',
    );
    state = state.copyWith(
      isDownloading: true,
      downloadingModelId: modelId,
      clearProgress: true,
      clearError: true,
    );

    final stream = ref
        .read(slmModelManagerProvider)
        .downloadModel(
          config: config,
          modelsDir: modelsDir,
          cancelToken: _cancelToken,
        );

    _sub = stream.listen(
      (progress) {
        if (progress.isComplete) {
          AppLogger.info(
            'SlmDownload',
            'GGUF model download complete id=$modelId.',
          );
          final existing = state.statusesById[modelId];
          final updatedStatuses = Map<String, SlmModelStatus>.from(
            state.statusesById,
          );
          updatedStatuses[modelId] = SlmModelStatus(
            installState: existing?.isRamCompatible == false
                ? SlmModelInstallState.incompatibleDevice
                : SlmModelInstallState.installed,
            modelPath: progress.outputPath,
            version: config.version,
            deviceRamMb: existing?.deviceRamMb,
            minRamMb: config.minRamMb,
            checksumVerified: true,
            downloadedBytes: progress.bytesReceived,
          );
          state = state.copyWith(
            progress: progress,
            isDownloading: false,
            clearDownloadingModelId: true,
            activeModelId: modelId,
            statusesById: updatedStatuses,
            clearError: true,
          );
          unawaited(selectActiveModel(modelId));
          unawaited(refreshStatus(verifySha256: false));
        } else {
          state = state.copyWith(progress: progress, isDownloading: true);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.error(
          'SlmDownload',
          'GGUF download failed id=$modelId',
          error,
          stackTrace,
        );
        final msg = error is SlmModelException
            ? error.userMessage
            : (error is IngestFailure
                  ? error.userMessage
                  : 'Model download failed: $error');
        state = state.copyWith(
          isDownloading: false,
          clearDownloadingModelId: true,
          errorMessage: msg,
        );
        unawaited(refreshStatus());
      },
    );
  }

  void pauseDownload() {
    _cancelToken?.cancel();
  }

  Future<void> deleteModel([SlmModelConfigDto? target]) async {
    final remote = await _readRemoteConfig();
    if (remote == null) {
      return;
    }
    final preferredId = ref
        .read(userPreferencesProvider)
        .value
        ?.selectedSlmModelId;
    final config = target ?? remote.resolveSlmModel(preferredId);
    final modelsDir = await ref.read(slmModelsDirectoryProvider)();
    await ref.read(slmRuntimeProvider).dispose();
    await ref
        .read(slmModelManagerProvider)
        .deleteModel(config: config, modelsDir: modelsDir);
    state = state.copyWith(clearProgress: true, clearError: true);
    await refreshStatus();
  }
}

final slmModelDownloadControllerProvider =
    NotifierProvider<SlmModelDownloadController, SlmModelDownloadState>(
      SlmModelDownloadController.new,
    );
