import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_video/return_code.dart';

import '../../core/interfaces/video_renderer.dart';
import '../../core/logging/app_logger.dart';
import 'ass_subtitle_builder.dart';
import 'ffmpeg_command_builder.dart';

/// [VideoRenderer] backed by LGPL-3.0 `ffmpeg_kit_flutter_new_video`.
class FfmpegVideoRenderer implements VideoRenderer {
  FfmpegVideoRenderer({
    AssSubtitleBuilder? assBuilder,
    FfmpegCommandBuilder? commandBuilder,
  }) : _assBuilder = assBuilder ?? const AssSubtitleBuilder(),
       _commandBuilder = commandBuilder ?? const FfmpegCommandBuilder();

  final AssSubtitleBuilder _assBuilder;
  final FfmpegCommandBuilder _commandBuilder;

  int? _activeSessionId;
  bool _cancelRequested = false;
  bool _fontsInitialized = false;
  BlurFilterMode? _detectedBlurMode;

  Future<BlurFilterMode> _resolveBlurMode() async {
    if (_detectedBlurMode != null) {
      return _detectedBlurMode!;
    }
    try {
      final probe = await FFmpegKit.execute('-hide_banner -filters');
      final logs = await probe.getAllLogsAsString() ?? '';
      final hasGblur = RegExp(r'\bgblur\b').hasMatch(logs);
      final hasAss = RegExp(r'\bass\b').hasMatch(logs);
      AppLogger.info(
        'FFmpeg',
        'Filter capabilities: gblur=$hasGblur ass=$hasAss',
      );
      _detectedBlurMode = hasGblur
          ? BlurFilterMode.gblur
          : BlurFilterMode.scaleDownUp;
    } catch (e) {
      AppLogger.warn(
        'FFmpeg',
        'Filter probe failed; using scaleDownUp blur',
        e,
      );
      _detectedBlurMode = BlurFilterMode.scaleDownUp;
    }
    return _detectedBlurMode!;
  }

  Future<void> _ensureAndroidFontsConfigured() async {
    if (_fontsInitialized || !Platform.isAndroid) {
      return;
    }
    try {
      await FFmpegKitConfig.setFontDirectoryList(
        const ['/system/fonts', '/system/font'],
        const {'Arial': 'Roboto', 'Sans': 'Roboto'},
      );
      _fontsInitialized = true;
      AppLogger.info('FFmpeg', 'Registered Android system font directories.');
    } catch (e) {
      AppLogger.warn(
        'FFmpeg',
        'Failed to register Android font directories',
        e,
      );
    }
  }

  @override
  Stream<RenderProgress> renderClip(RenderClipRequest request) async* {
    if (request.channelName.trim().isEmpty) {
      throw const RenderFailure(
        userMessage: 'Source channel credit is mandatory before rendering.',
      );
    }
    if (request.clipDuration <= Duration.zero) {
      throw const RenderFailure(
        userMessage: 'Trim end time must be after start time.',
      );
    }
    if (!await File(request.sourceVideoPath).exists()) {
      throw const RenderFailure(
        userMessage: 'Downloaded source video file not found on device.',
      );
    }

    _cancelRequested = false;
    _activeSessionId = null;

    await _ensureAndroidFontsConfigured();
    final detectedBlur = await _resolveBlurMode();
    final blurMode = request.preferGblur ? BlurFilterMode.gblur : detectedBlur;

    final outFile = File(request.outputPath);
    await outFile.parent.create(recursive: true);
    final partOutputPath = '${request.outputPath}.part.mp4';
    final dims = _commandBuilder.resolveDimensions(request.targetHeight);

    yield RenderProgress(
      fraction: 0.02,
      stage: RenderStage.preparing,
      outputPath: request.outputPath,
    );

    final assPath =
        request.assSubtitlePath ?? '${request.outputPath}.captions.ass';
    final assScript = _assBuilder.build(
      clipStart: request.start,
      clipEnd: request.end,
      captions: request.captions,
      channelName: request.channelName,
      captionsEnabled: request.captionsEnabled,
      captionStyle: request.captionStyle,
      captionColor: request.captionColor,
      captionBackground: request.captionBackground,
      playResX: dims.width,
      playResY: dims.height,
    );
    await File(assPath).writeAsString(assScript);

    final primaryCodec = _commandBuilder.selectHardwareEncoder(
      isIos: Platform.isIOS || Platform.isMacOS,
      isAndroid: Platform.isAndroid,
      disabledEncoders: request.disabledHardwareEncoders,
    );

    final codecsToTry = <String>[
      primaryCodec,
      if (primaryCodec != 'mpeg4') 'mpeg4',
    ];

    try {
      String? lastFailure;
      for (var i = 0; i < codecsToTry.length; i++) {
        if (_cancelRequested) {
          throw const RenderFailure(
            userMessage: 'Render cancelled.',
            isCancelled: true,
          );
        }

        final partFile = File(partOutputPath);
        if (await partFile.exists()) {
          await partFile.delete();
        }

        final codec = codecsToTry[i];
        final args = _commandBuilder.buildArguments(
          sourceVideoPath: request.sourceVideoPath,
          outputPath: partOutputPath,
          assSubtitlePath: assPath,
          start: request.start,
          duration: request.clipDuration,
          targetHeight: request.targetHeight,
          videoCodec: codec,
          blurMode: blurMode,
          bitrate720p: request.bitrate720p,
          bitrate1080p: request.bitrate1080p,
        );
        AppLogger.info(
          'FFmpeg',
          'Attempt ${i + 1}/${codecsToTry.length} codec=$codec height=${request.targetHeight} start=${request.start.inMilliseconds}ms dur=${request.clipDuration.inMilliseconds}ms',
        );

        final progressController = StreamController<RenderProgress>();
        final completer = Completer<FFmpegSession>();

        final session = await FFmpegKit.executeWithArgumentsAsync(
          args,
          (completedSession) {
            if (!completer.isCompleted) {
              completer.complete(completedSession);
            }
            if (!progressController.isClosed) {
              progressController.close();
            }
          },
          null,
          (stats) {
            final totalMs = request.clipDuration.inMilliseconds;
            final currentMs = stats.getTime();
            if (totalMs > 0 && !progressController.isClosed) {
              final frac = (currentMs / totalMs).clamp(0.05, 0.95);
              progressController.add(
                RenderProgress(
                  fraction: frac,
                  stage: RenderStage.rendering,
                  outputPath: request.outputPath,
                  elapsed: Duration(milliseconds: currentMs),
                ),
              );
            }
          },
        );

        _activeSessionId = session.getSessionId();
        await for (final event in progressController.stream) {
          yield event;
        }

        final finished = await completer.future;
        final rc = await finished.getReturnCode();

        if (_cancelRequested || ReturnCode.isCancel(rc)) {
          _activeSessionId = null;
          throw const RenderFailure(
            userMessage: 'Render cancelled.',
            isCancelled: true,
          );
        }

        if (ReturnCode.isSuccess(rc) && await partFile.exists()) {
          _activeSessionId = null;
          yield RenderProgress(
            fraction: 0.98,
            stage: RenderStage.finalizing,
            outputPath: request.outputPath,
            elapsed: request.clipDuration,
          );

          if (await outFile.exists()) {
            await outFile.delete();
          }
          await partFile.rename(request.outputPath);

          yield RenderProgress(
            fraction: 1.0,
            stage: RenderStage.completed,
            outputPath: request.outputPath,
            elapsed: request.clipDuration,
            isComplete: true,
          );
          return;
        }

        final logs = await finished.getAllLogsAsString();
        lastFailure = _summarizeFailureLog(logs, rc?.getValue(), codec);
        AppLogger.warn('FFmpeg', 'Render attempt failed: $lastFailure');
        if (logs != null && logs.trim().isNotEmpty) {
          final tail = logs
              .trim()
              .split('\n')
              .reversed
              .take(15)
              .toList()
              .reversed
              .join('\n');
          AppLogger.warn('FFmpegLogs', tail);
        }
      }

      _activeSessionId = null;
      AppLogger.error('FFmpeg', 'All render attempts failed: $lastFailure');
      throw RenderFailure(
        userMessage:
            'On-device rendering failed (${lastFailure ?? 'unknown error'}).',
        technicalDetail: lastFailure,
      );
    } finally {
      await _cleanupScratchFiles(
        assPath: assPath,
        partOutputPath: partOutputPath,
      );
    }
  }

  Future<void> _cleanupScratchFiles({
    required String assPath,
    required String partOutputPath,
  }) async {
    for (final path in [assPath, partOutputPath]) {
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (e) {
        AppLogger.warn('FFmpeg', 'Could not delete scratch file $path', e);
      }
    }
  }

  String _summarizeFailureLog(String? logs, int? returnCode, String codec) {
    if (logs == null || logs.trim().isEmpty) {
      return '$codec exit=$returnCode';
    }
    final lines = logs
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final errorLines = lines.where((l) {
      final lower = l.toLowerCase();
      return lower.contains('error') ||
          lower.contains('invalid') ||
          lower.contains('cannot') ||
          lower.contains('no such') ||
          lower.contains('failed');
    }).toList();
    final tail = (errorLines.isNotEmpty ? errorLines : lines);
    final snippet = tail.reversed.take(2).toList().reversed.join(' | ');
    return '$codec exit=$returnCode: $snippet';
  }

  @override
  Future<void> cancelActiveRender() async {
    _cancelRequested = true;
    final id = _activeSessionId;
    if (id != null) {
      await FFmpegKit.cancel(id);
    }
  }
}
