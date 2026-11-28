import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';

/// Downloads a remote media URL to [destinationPath] using buffered file I/O,
/// throttled UI progress updates, and parallel HTTP `Range` workers in a
/// background isolate for large files.
class ResumableDownloader {
  ResumableDownloader({
    HttpClient? httpClient,
    this.parallelConnections = 4,
    this.parallelThresholdBytes = 4 * 1024 * 1024,
  }) : _customHttpClient = httpClient;

  final HttpClient? _customHttpClient;
  final int parallelConnections;
  final int parallelThresholdBytes;

  static const _redirectCodes = {301, 302, 303, 307, 308};
  static const _writeBufferBytes = 512 * 1024;
  static const _progressInterval = Duration(milliseconds: 200);

  Stream<DownloadProgress> download({
    required Uri url,
    required String destinationPath,
    int? expectedTotalBytes,
    IngestCancelToken? cancelToken,
  }) {
    if (cancelToken?.isCancelled ?? false) {
      return Stream.error(
        const IngestFailure(
          kind: IngestFailureKind.cancelled,
          userMessage: 'Download paused. You can resume anytime.',
        ),
      );
    }

    // If a custom HttpClient was injected (e.g. unit test mocks), run in-isolate.
    if (_customHttpClient != null) {
      return _runDownloadCore(
        client: _customHttpClient,
        url: url,
        destinationPath: destinationPath,
        expectedTotalBytes: expectedTotalBytes,
        parallelConnections: parallelConnections,
        parallelThresholdBytes: parallelThresholdBytes,
        isCancelled: () => cancelToken?.isCancelled ?? false,
      );
    }

    // Production path: run all HTTP sockets & file writes in a dedicated
    // background isolate so the Flutter UI thread never stalls.
    return _runInBackgroundIsolate(
      url: url,
      destinationPath: destinationPath,
      expectedTotalBytes: expectedTotalBytes,
      parallelConnections: parallelConnections,
      parallelThresholdBytes: parallelThresholdBytes,
      cancelToken: cancelToken,
    );
  }

  static Stream<DownloadProgress> _runInBackgroundIsolate({
    required Uri url,
    required String destinationPath,
    required int? expectedTotalBytes,
    required int parallelConnections,
    required int parallelThresholdBytes,
    IngestCancelToken? cancelToken,
  }) {
    final controller = StreamController<DownloadProgress>();
    final receivePort = ReceivePort();
    Isolate? worker;
    SendPort? cancelPort;
    var closed = false;

    void cancelWorker() {
      cancelPort?.send(true);
    }

    cancelToken?.addListener(cancelWorker);

    controller.onCancel = () {
      cancelWorker();
      closed = true;
      receivePort.close();
      worker?.kill(priority: Isolate.immediate);
    };

    () async {
      try {
        worker = await Isolate.spawn(_isolateEntry, (
          sendPort: receivePort.sendPort,
          url: url.toString(),
          destinationPath: destinationPath,
          expectedTotalBytes: expectedTotalBytes,
          parallelConnections: parallelConnections,
          parallelThresholdBytes: parallelThresholdBytes,
        ));

        await for (final msg in receivePort) {
          if (msg is SendPort) {
            cancelPort = msg;
            if (cancelToken?.isCancelled ?? false) {
              cancelPort?.send(true);
            }
          } else if (msg is Map<String, Object?>) {
            final type = msg['type'] as String?;
            if (type == 'progress') {
              if (!closed && !controller.isClosed) {
                controller.add(
                  DownloadProgress(
                    bytesReceived: msg['bytesReceived']! as int,
                    totalBytes: msg['totalBytes'] as int?,
                    resumedFromBytes: msg['resumedFromBytes']! as int,
                    outputPath: msg['outputPath']! as String,
                    isComplete: msg['isComplete']! as bool,
                  ),
                );
              }
            } else if (type == 'log') {
              AppLogger.info('Downloader', msg['message']! as String);
            } else if (type == 'error') {
              final kindName = msg['kind'] as String?;
              final kind = IngestFailureKind.values.firstWhere(
                (k) => k.name == kindName,
                orElse: () => IngestFailureKind.networkError,
              );
              if (!closed && !controller.isClosed) {
                controller.addError(
                  IngestFailure(
                    kind: kind,
                    userMessage: msg['userMessage']! as String,
                    technicalDetail: msg['technicalDetail'] as String?,
                  ),
                );
              }
              break;
            } else if (type == 'done') {
              break;
            }
          }
        }
      } catch (e) {
        if (!closed && !controller.isClosed) {
          controller.addError(
            IngestFailure(
              kind: IngestFailureKind.networkError,
              userMessage: 'Download interrupted. Retry to resume.',
              technicalDetail: e.toString(),
            ),
          );
        }
      } finally {
        closed = true;
        receivePort.close();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }();

    return controller.stream;
  }

  static Future<void> _isolateEntry(
    ({
      SendPort sendPort,
      String url,
      String destinationPath,
      int? expectedTotalBytes,
      int parallelConnections,
      int parallelThresholdBytes,
    })
    args,
  ) async {
    final controlPort = ReceivePort();
    var cancelled = false;
    controlPort.listen((msg) {
      if (msg == true) {
        cancelled = true;
      }
    });
    args.sendPort.send(controlPort.sendPort);

    final client = HttpClient()
      ..autoUncompress = false
      ..maxConnectionsPerHost = args.parallelConnections + 2
      ..connectionTimeout = const Duration(seconds: 20);

    try {
      await for (final progress in _runDownloadCore(
        client: client,
        url: Uri.parse(args.url),
        destinationPath: args.destinationPath,
        expectedTotalBytes: args.expectedTotalBytes,
        parallelConnections: args.parallelConnections,
        parallelThresholdBytes: args.parallelThresholdBytes,
        isCancelled: () => cancelled,
        logFn: (m) => args.sendPort.send({'type': 'log', 'message': m}),
      )) {
        args.sendPort.send({
          'type': 'progress',
          'bytesReceived': progress.bytesReceived,
          'totalBytes': progress.totalBytes,
          'resumedFromBytes': progress.resumedFromBytes,
          'outputPath': progress.outputPath,
          'isComplete': progress.isComplete,
        });
      }
      args.sendPort.send({'type': 'done'});
    } on IngestFailure catch (e) {
      args.sendPort.send({
        'type': 'error',
        'kind': e.kind.name,
        'userMessage': e.userMessage,
        'technicalDetail': e.technicalDetail,
      });
    } catch (e) {
      args.sendPort.send({
        'type': 'error',
        'kind': IngestFailureKind.networkError.name,
        'userMessage': 'Download interrupted. Retry to resume.',
        'technicalDetail': e.toString(),
      });
    } finally {
      controlPort.close();
      client.close(force: true);
    }
  }

  static Future<({Uri finalUri, HttpClientResponse response})>
  _openFollowingRedirects(
    HttpClient client,
    Uri url, {
    int? rangeStart,
    int? rangeEnd,
    int maxRedirects = 8,
    void Function(String)? logFn,
  }) async {
    var currentUrl = url;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      final request = await client.getUrl(currentUrl);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'ClipForge/1.0');
      if (rangeStart != null) {
        final rangeSpec = rangeEnd != null
            ? 'bytes=$rangeStart-$rangeEnd'
            : 'bytes=$rangeStart-';
        request.headers.set(HttpHeaders.rangeHeader, rangeSpec);
      }
      final response = await request.close();
      if (_redirectCodes.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (location == null || location.isEmpty) {
          throw const IngestFailure(
            kind: IngestFailureKind.networkError,
            userMessage:
                'Download server returned a redirect without a target URL.',
          );
        }
        currentUrl = currentUrl.resolve(location);
        (logFn ?? (m) => AppLogger.info('Downloader', m))(
          'Redirect (${response.statusCode}) hop=${hop + 1} -> ${currentUrl.host}',
        );
        continue;
      }
      return (finalUri: currentUrl, response: response);
    }
    throw const IngestFailure(
      kind: IngestFailureKind.networkError,
      userMessage: 'Too many redirects while starting download.',
    );
  }

  static Stream<DownloadProgress> _runDownloadCore({
    required HttpClient client,
    required Uri url,
    required String destinationPath,
    required int? expectedTotalBytes,
    required int parallelConnections,
    required int parallelThresholdBytes,
    required bool Function() isCancelled,
    void Function(String)? logFn,
  }) async* {
    final finalFile = File(destinationPath);
    await finalFile.parent.create(recursive: true);

    final partFile = File('$destinationPath.part');
    final firstSliceFile = File('$destinationPath.part.0');
    var existingOffset = await partFile.exists() ? await partFile.length() : 0;

    // If previous parallel per-slice `.part.0` exists, resume parallel chunks cleanly.
    if (await firstSliceFile.exists() && parallelConnections > 1) {
      yield* _resumeOrRunParallel(
        client: client,
        canonicalUrl: url,
        destinationPath: destinationPath,
        expectedTotalBytes: expectedTotalBytes,
        parallelConnections: parallelConnections,
        isCancelled: isCancelled,
        logFn: logFn,
      );
      return;
    }

    ({Uri finalUri, HttpClientResponse response}) opened;
    try {
      opened = await _openFollowingRedirects(
        client,
        url,
        rangeStart: existingOffset > 0 ? existingOffset : null,
        logFn: logFn,
      );
    } on IngestFailure {
      rethrow;
    } on SocketException catch (e) {
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage:
            'Network connection interrupted. Retry to resume from where it stopped.',
        technicalDetail: e.message,
      );
    } on TimeoutException catch (e) {
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage: 'Download timed out. Retry to resume.',
        technicalDetail: e.message,
      );
    } on HttpException catch (e) {
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage: 'HTTP error during download: ${e.message}',
        technicalDetail: e.message,
      );
    }

    var response = opened.response;
    var resolvedUri = opened.finalUri;

    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
        existingOffset > 0) {
      await response.drain<void>();
      existingOffset = 0;
      final retry = await _openFollowingRedirects(client, url, logFn: logFn);
      response = retry.response;
      resolvedUri = retry.finalUri;
    }

    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      await response.drain<void>();
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage:
            'Stream server returned HTTP ${response.statusCode}. Please try again.',
        technicalDetail: 'HTTP ${response.statusCode}',
      );
    }

    final isResumed =
        response.statusCode == HttpStatus.partialContent && existingOffset > 0;
    final resumeOffset = isResumed ? existingOffset : 0;
    final responseLength = response.contentLength >= 0
        ? response.contentLength
        : null;
    final totalBytes = isResumed
        ? (responseLength != null
              ? resumeOffset + responseLength
              : expectedTotalBytes)
        : (responseLength ?? expectedTotalBytes);

    final acceptRanges =
        (response.headers.value(HttpHeaders.acceptRangesHeader) ?? '')
            .toLowerCase()
            .contains('bytes') ||
        response.statusCode == HttpStatus.partialContent;

    // For fresh large downloads that support HTTP Range, switch to parallel
    // Range workers for full CDN bandwidth saturation.
    if (!isResumed &&
        parallelConnections > 1 &&
        acceptRanges &&
        totalBytes != null &&
        totalBytes >= parallelThresholdBytes) {
      unawaited(
        response.detachSocket().then((s) => s.destroy()).catchError((_) {}),
      );
      yield* _resumeOrRunParallel(
        client: client,
        canonicalUrl: url,
        resolvedTargetUrl: resolvedUri,
        knownTotalBytes: totalBytes,
        destinationPath: destinationPath,
        expectedTotalBytes: totalBytes,
        parallelConnections: parallelConnections,
        isCancelled: isCancelled,
        logFn: logFn,
      );
      return;
    }

    // Fast buffered single-stream fallback (handles chunked / small / legacy .part).
    final raf = await partFile.open(
      mode: isResumed ? FileMode.append : FileMode.write,
    );
    var received = resumeOffset;
    final buffer = BytesBuilder(copy: false);
    var lastYield = DateTime.fromMillisecondsSinceEpoch(0);

    Future<void> flushBuffer() async {
      if (buffer.isNotEmpty) {
        final bytes = buffer.takeBytes();
        raf.writeFromSync(bytes);
      }
    }

    try {
      yield DownloadProgress(
        bytesReceived: received,
        totalBytes: totalBytes,
        resumedFromBytes: resumeOffset,
        outputPath: destinationPath,
      );

      await for (final chunk in response) {
        if (isCancelled()) {
          throw const IngestFailure(
            kind: IngestFailureKind.cancelled,
            userMessage:
                'Download paused. Progress is saved so you can resume.',
          );
        }
        buffer.add(chunk);
        received += chunk.length;
        if (buffer.length >= _writeBufferBytes) {
          await flushBuffer();
        }
        final now = DateTime.now();
        if (now.difference(lastYield) >= _progressInterval) {
          lastYield = now;
          yield DownloadProgress(
            bytesReceived: received,
            totalBytes: totalBytes,
            resumedFromBytes: resumeOffset,
            outputPath: destinationPath,
          );
        }
      }

      await flushBuffer();
      await raf.close();

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(destinationPath);

      yield DownloadProgress(
        bytesReceived: received,
        totalBytes: totalBytes ?? received,
        resumedFromBytes: resumeOffset,
        outputPath: destinationPath,
        isComplete: true,
      );
    } on IngestFailure {
      await flushBuffer();
      await raf.close();
      rethrow;
    } on SocketException catch (e) {
      await flushBuffer();
      await raf.close();
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage:
            'Network connection dropped. Retry to resume from ${(received / (1024 * 1024)).toStringAsFixed(1)} MB.',
        technicalDetail: e.message,
      );
    } catch (e) {
      await flushBuffer();
      await raf.close();
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage: 'Download interrupted. Retry to resume.',
        technicalDetail: e.toString(),
      );
    }
  }

  static Stream<DownloadProgress> _resumeOrRunParallel({
    required HttpClient client,
    required Uri canonicalUrl,
    Uri? resolvedTargetUrl,
    int? knownTotalBytes,
    required String destinationPath,
    required int? expectedTotalBytes,
    required int parallelConnections,
    required bool Function() isCancelled,
    void Function(String)? logFn,
  }) async* {
    // Always resolve a fresh redirect target on resume so CDN signatures stay valid.
    Uri targetUri;
    int totalBytes;
    if (resolvedTargetUrl != null && knownTotalBytes != null) {
      targetUri = resolvedTargetUrl;
      totalBytes = knownTotalBytes;
    } else {
      final probe = await _openFollowingRedirects(
        client,
        canonicalUrl,
        rangeStart: 0,
        rangeEnd: 0,
        logFn: logFn,
      );
      final resp = probe.response;
      final contentRange = resp.headers.value(HttpHeaders.contentRangeHeader);
      await resp.drain<void>();
      if (resp.statusCode != HttpStatus.partialContent &&
          resp.statusCode != HttpStatus.ok) {
        throw IngestFailure(
          kind: IngestFailureKind.networkError,
          userMessage:
              'Stream server returned HTTP ${resp.statusCode}. Please try again.',
          technicalDetail: 'HTTP ${resp.statusCode}',
        );
      }
      targetUri = probe.finalUri;
      final parsedTotal = _parseTotalFromContentRange(contentRange);
      final resolvedTotal =
          parsedTotal ??
          (resp.contentLength > 1 ? resp.contentLength : expectedTotalBytes);
      if (resolvedTotal == null || resolvedTotal <= 0) {
        yield* _runDownloadCore(
          client: client,
          url: canonicalUrl,
          destinationPath: destinationPath,
          expectedTotalBytes: expectedTotalBytes,
          parallelConnections: 1,
          parallelThresholdBytes: 1 << 60,
          isCancelled: isCancelled,
          logFn: logFn,
        );
        return;
      }
      totalBytes = resolvedTotal;
    }

    final count = parallelConnections.clamp(2, 8);
    final chunkSize = (totalBytes / count).ceil();
    final slices = <_SliceTask>[];
    for (var i = 0; i < count; i++) {
      final start = i * chunkSize;
      if (start >= totalBytes) {
        break;
      }
      final end = ((i + 1) * chunkSize - 1).clamp(start, totalBytes - 1);
      final file = File('$destinationPath.part.$i');
      final existingLen = file.existsSync() ? file.lengthSync() : 0;
      final expectedLen = end - start + 1;
      // Guard against stale/oversized slice files from a different model version.
      final validExisting = existingLen <= expectedLen ? existingLen : 0;
      slices.add(
        _SliceTask(
          index: i,
          start: start,
          end: end,
          cursor: start + validExisting,
          file: file,
          truncateOnStart: existingLen > expectedLen,
        ),
      );
    }

    final resumedBytes = slices.fold<int>(
      0,
      (sum, s) => sum + (s.cursor - s.start),
    );
    (logFn ?? (m) => AppLogger.info('Downloader', m))(
      'Parallel download (${slices.length} streams) total=$totalBytes resumed=$resumedBytes host=${targetUri.host}',
    );

    final progressController = StreamController<DownloadProgress>();
    var currentReceived = resumedBytes;

    final ticker = Timer.periodic(_progressInterval, (_) {
      if (!progressController.isClosed) {
        progressController.add(
          DownloadProgress(
            bytesReceived: currentReceived,
            totalBytes: totalBytes,
            resumedFromBytes: resumedBytes,
            outputPath: destinationPath,
          ),
        );
      }
    });

    Future<void> runSlice(_SliceTask slice) async {
      if (slice.cursor > slice.end) {
        return;
      }
      final raf = await slice.file.open(
        mode: slice.truncateOnStart ? FileMode.write : FileMode.append,
      );
      final buf = BytesBuilder(copy: false);

      void flushSync() {
        if (buf.isNotEmpty) {
          raf.writeFromSync(buf.takeBytes());
        }
      }

      try {
        while (slice.cursor <= slice.end) {
          if (isCancelled()) {
            throw const IngestFailure(
              kind: IngestFailureKind.cancelled,
              userMessage:
                  'Download paused. Progress is saved so you can resume.',
            );
          }
          final opened = await _openFollowingRedirects(
            client,
            targetUri,
            rangeStart: slice.cursor,
            rangeEnd: slice.end,
          );
          final resp = opened.response;
          if (resp.statusCode != HttpStatus.partialContent &&
              resp.statusCode != HttpStatus.ok) {
            await resp.drain<void>();
            throw IngestFailure(
              kind: IngestFailureKind.networkError,
              userMessage:
                  'Download server returned HTTP ${resp.statusCode}. Please try again.',
              technicalDetail: 'HTTP ${resp.statusCode}',
            );
          }

          await for (final data in resp) {
            if (isCancelled()) {
              throw const IngestFailure(
                kind: IngestFailureKind.cancelled,
                userMessage:
                    'Download paused. Progress is saved so you can resume.',
              );
            }
            buf.add(data);
            slice.cursor += data.length;
            currentReceived += data.length;
            if (buf.length >= _writeBufferBytes) {
              flushSync();
            }
          }
          flushSync();
        }
      } finally {
        flushSync();
        await raf.close();
      }
    }

    unawaited(() async {
      try {
        progressController.add(
          DownloadProgress(
            bytesReceived: currentReceived,
            totalBytes: totalBytes,
            resumedFromBytes: resumedBytes,
            outputPath: destinationPath,
          ),
        );
        await Future.wait([for (final s in slices) runSlice(s)]);
        ticker.cancel();

        // Merge slices sequentially into temp file, then atomically rename.
        final combinedPart = File('$destinationPath.part');
        final outSink = combinedPart.openWrite(mode: FileMode.write);
        for (final s in slices) {
          await outSink.addStream(s.file.openRead());
        }
        await outSink.flush();
        await outSink.close();

        final finalFile = File(destinationPath);
        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await combinedPart.rename(destinationPath);
        for (final s in slices) {
          if (await s.file.exists()) {
            await s.file.delete();
          }
        }

        if (!progressController.isClosed) {
          progressController.add(
            DownloadProgress(
              bytesReceived: currentReceived,
              totalBytes: totalBytes,
              resumedFromBytes: resumedBytes,
              outputPath: destinationPath,
              isComplete: true,
            ),
          );
          await progressController.close();
        }
      } catch (e) {
        ticker.cancel();
        if (!progressController.isClosed) {
          progressController.addError(e);
          await progressController.close();
        }
      }
    }());

    yield* progressController.stream;
  }

  static int? _parseTotalFromContentRange(String? header) {
    if (header == null) {
      return null;
    }
    final match = RegExp(r'bytes\s+\d+-\d+/(\d+)').firstMatch(header);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(1)!);
  }
}

class _SliceTask {
  _SliceTask({
    required this.index,
    required this.start,
    required this.end,
    required this.cursor,
    required this.file,
    required this.truncateOnStart,
  });

  final int index;
  final int start;
  final int end;
  int cursor;
  final File file;
  final bool truncateOnStart;
}
