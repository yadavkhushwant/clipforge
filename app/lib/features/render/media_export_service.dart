import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

/// Abstract exporter so gallery-save and native share can be mocked in tests.
abstract class MediaExporter {
  Future<void> saveToGallery(String videoPath);
  Future<void> shareVideo(String videoPath, {String? text});
}

class DeviceMediaExporter implements MediaExporter {
  const DeviceMediaExporter();

  @override
  Future<void> saveToGallery(String videoPath) async {
    final hasAccess = await Gal.hasAccess(toAlbum: true);
    if (!hasAccess) {
      final granted = await Gal.requestAccess(toAlbum: true);
      if (!granted) {
        throw Exception('Gallery permission was denied.');
      }
    }
    await Gal.putVideo(videoPath, album: 'ClipForge');
  }

  @override
  Future<void> shareVideo(String videoPath, {String? text}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(videoPath)],
        text: text,
      ),
    );
  }
}
