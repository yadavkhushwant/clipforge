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
      if (cached != null) {
        return cached.data.slmModel;
      }
      final loaded = await ref.read(remoteConfigProvider.future);
      return loaded?.data.slmModel;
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
    this.status,
    this.progress,
    this.errorMessage,
  });

  final bool isLoading;
  final bool isDownloading;
  final SlmModelStatus? status;
  final DownloadProgress? progress;
  final String? errorMessage;

  SlmModelDownloadState copyWith({
    bool? isLoading,
    bool? isDownloading,
    SlmModelStatus? status,
    DownloadProgress? progress,
    bool clearProgress = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SlmModelDownloadState(
      isLoading: isLoading ?? this.isLoading,
      isDownloading: isDownloading ?? this.isDownloading,
      status: status ?? this.status,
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
    ref.onDispose(() {
      _cancelToken?.cancel();
      _sub?.cancel();
    });
    Future.microtask(refreshStatus);
    return const SlmModelDownloadState(isLoading: true);
  }

  Future<SlmModelConfigDto?> _readConfig() async {
    final current = ref.read(remoteConfigProvider).value;
    if (current != null) {
      return current.data.slmModel;
    }
    final loaded = await ref.read(remoteConfigProvider.future);
    return loaded?.data.slmModel;
  }

  Future<void> refreshStatus() async {
    final config = await _readConfig();
    if (config == null) {
      state = state.copyWith(isLoading: false);
      return;
    }
    final modelsDir = await ref.read(slmModelsDirectoryProvider)();
    final status = await ref
        .read(slmModelManagerProvider)
        .inspectStatus(config: config, modelsDir: modelsDir);
    state = state.copyWith(isLoading: false, status: status, clearError: true);
  }

  Future<void> startOrResumeDownload() async {
    if (state.isDownloading) {
      return;
    }
    final config = await _readConfig();
    if (config == null) {
      state = state.copyWith(
        errorMessage: 'Sync remote config first to get GGUF model metadata.',
      );
      return;
    }

    unawaited(_sub?.cancel());
    _cancelToken = IngestCancelToken();
    final modelsDir = await ref.read(slmModelsDirectoryProvider)();

    AppLogger.info(
      'SlmDownload',
      'Starting GGUF model download version=${config.version} url=${config.url}',
    );
    state = state.copyWith(isDownloading: true, clearError: true);

    final stream = ref
        .read(slmModelManagerProvider)
        .downloadModel(
          config: config,
          modelsDir: modelsDir,
          cancelToken: _cancelToken,
        );

    _sub = stream.listen(
      (progress) {
        state = state.copyWith(
          progress: progress,
          isDownloading: !progress.isComplete,
        );
        if (progress.isComplete) {
          AppLogger.info('SlmDownload', 'GGUF model download complete.');
          unawaited(refreshStatus());
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.error(
          'SlmDownload',
          'GGUF download failed',
          error,
          stackTrace,
        );
        final msg = error is SlmModelException
            ? error.userMessage
            : (error is IngestFailure
                  ? error.userMessage
                  : 'Model download failed: $error');
        state = state.copyWith(isDownloading: false, errorMessage: msg);
        unawaited(refreshStatus());
      },
    );
  }

  void pauseDownload() {
    _cancelToken?.cancel();
  }

  Future<void> deleteModel() async {
    final config = await _readConfig();
    if (config == null) {
      return;
    }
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
