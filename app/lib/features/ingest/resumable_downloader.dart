import 'dart:async';
import 'dart:io';

import '../../core/interfaces/youtube_source.dart';
import '../../core/logging/app_logger.dart';

/// Downloads a remote media URL to [destinationPath] using a `.part` file and
/// HTTP `Range` headers so interrupted downloads can resume cleanly.
class ResumableDownloader {
  ResumableDownloader({HttpClient? httpClient})
    : _httpClient = httpClient ?? HttpClient();

  final HttpClient _httpClient;

  static const _redirectCodes = {301, 302, 303, 307, 308};

  Future<HttpClientResponse> _getFollowingRedirects(
    Uri url, {
    required int offset,
    int maxRedirects = 8,
  }) async {
    var currentUrl = url;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      final request = await _httpClient.getUrl(currentUrl);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'ClipForge/1.0');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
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
        AppLogger.info(
          'Downloader',
          'Redirect (${response.statusCode}) hop=${hop + 1} -> ${currentUrl.host}',
        );
        continue;
      }
      return response;
    }
    throw const IngestFailure(
      kind: IngestFailureKind.networkError,
      userMessage: 'Too many redirects while starting download.',
    );
  }

  Stream<DownloadProgress> download({
    required Uri url,
    required String destinationPath,
    int? expectedTotalBytes,
    IngestCancelToken? cancelToken,
  }) async* {
    final finalFile = File(destinationPath);
    await finalFile.parent.create(recursive: true);

    final partFile = File('$destinationPath.part');
    var existingOffset = await partFile.exists() ? await partFile.length() : 0;

    if (cancelToken?.isCancelled ?? false) {
      throw const IngestFailure(
        kind: IngestFailureKind.cancelled,
        userMessage: 'Download paused. You can resume anytime.',
      );
    }

    HttpClientResponse response;
    try {
      response = await _getFollowingRedirects(url, offset: existingOffset);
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

    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
        existingOffset > 0) {
      // Existing .part is already >= remote size; restart cleanly.
      await response.drain<void>();
      existingOffset = 0;
      response = await _getFollowingRedirects(url, offset: 0);
    }

    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      await response.drain<void>();
      AppLogger.warn(
        'Downloader',
        'Download rejected host=${url.host} status=${response.statusCode}',
      );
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

    final sink = partFile.openWrite(
      mode: isResumed ? FileMode.append : FileMode.write,
    );
    var received = resumeOffset;

    try {
      yield DownloadProgress(
        bytesReceived: received,
        totalBytes: totalBytes,
        resumedFromBytes: resumeOffset,
        outputPath: destinationPath,
      );

      await for (final chunk in response) {
        if (cancelToken?.isCancelled ?? false) {
          throw const IngestFailure(
            kind: IngestFailureKind.cancelled,
            userMessage:
                'Download paused. Progress is saved so you can resume.',
          );
        }
        sink.add(chunk);
        received += chunk.length;
        yield DownloadProgress(
          bytesReceived: received,
          totalBytes: totalBytes,
          resumedFromBytes: resumeOffset,
          outputPath: destinationPath,
        );
      }

      await sink.flush();
      await sink.close();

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
      await sink.flush();
      await sink.close();
      rethrow;
    } on SocketException catch (e) {
      await sink.flush();
      await sink.close();
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage:
            'Network connection dropped. Retry to resume from ${(received / (1024 * 1024)).toStringAsFixed(1)} MB.',
        technicalDetail: e.message,
      );
    } catch (e) {
      await sink.flush();
      await sink.close();
      throw IngestFailure(
        kind: IngestFailureKind.networkError,
        userMessage: 'Download interrupted. Retry to resume.',
        technicalDetail: e.toString(),
      );
    }
  }
}
