enum BlurFilterMode {
  scaleDownUp,
  gblur,
}

/// Builds non-GPL FFmpeg argument lists for 9:16 reframed reels with burned-in
/// ASS captions + credit overlay and hardware-accelerated encoding.
class FfmpegCommandBuilder {
  const FfmpegCommandBuilder();

  ({int width, int height}) resolveDimensions(int targetHeight) {
    if (targetHeight >= 1080) {
      return (width: 1080, height: 1920);
    }
    return (width: 720, height: 1280);
  }

  String selectHardwareEncoder({
    required bool isIos,
    required bool isAndroid,
    List<String> disabledEncoders = const [],
  }) {
    final disabled = disabledEncoders.map((e) => e.toLowerCase()).toSet();
    if (isIos && !disabled.contains('h264_videotoolbox')) {
      return 'h264_videotoolbox';
    }
    if (isAndroid && !disabled.contains('h264_mediacodec')) {
      return 'h264_mediacodec';
    }
    return 'mpeg4';
  }

  /// Builds FFmpeg CLI arguments for a single render attempt.
  List<String> buildArguments({
    required String sourceVideoPath,
    required String outputPath,
    required String assSubtitlePath,
    required Duration start,
    required Duration duration,
    required int targetHeight,
    required String videoCodec,
    BlurFilterMode blurMode = BlurFilterMode.scaleDownUp,
    String bitrate720p = '3500k',
    String bitrate1080p = '6000k',
  }) {
    final dims = resolveDimensions(targetHeight);
    final w = dims.width;
    final h = dims.height;
    final bitrate = targetHeight >= 1080 ? bitrate1080p : bitrate720p;
    final escapedAss = _escapeFilterPath(assSubtitlePath);

    final blurStage = blurMode == BlurFilterMode.gblur
        ? 'gblur=sigma=20'
        : 'scale=36:64:flags=bicubic,scale=$w:$h:flags=bicubic';

    final filterComplex =
        '[0:v]split=2[bg][fg];'
        '[bg]scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,$blurStage[bgblur];'
        '[fg]scale=$w:-2:force_original_aspect_ratio=decrease[fgscaled];'
        "[bgblur][fgscaled]overlay=(W-w)/2:(H-h)/2,ass='$escapedAss',format=yuv420p[vout]";

    final codecArgs = videoCodec == 'mpeg4'
        ? <String>['-c:v', 'mpeg4', '-q:v', '4']
        : <String>['-c:v', videoCodec, '-b:v', bitrate, '-pix_fmt', 'yuv420p'];

    return <String>[
      '-y',
      '-ss',
      _formatSeconds(start),
      '-t',
      _formatSeconds(duration),
      '-i',
      sourceVideoPath,
      '-filter_complex',
      filterComplex,
      '-map',
      '[vout]',
      '-map',
      '0:a?',
      ...codecArgs,
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-movflags',
      '+faststart',
      outputPath,
    ];
  }

  String _formatSeconds(Duration d) =>
      (d.inMilliseconds / 1000.0).toStringAsFixed(3);

  String _escapeFilterPath(String path) => path
      .replaceAll('\\', '/')
      .replaceAll(':', r'\:')
      .replaceAll("'", r"\'");
}
