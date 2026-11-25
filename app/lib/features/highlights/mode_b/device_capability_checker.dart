import 'dart:io';

/// Abstract hardware/storage probe so RAM and disk checks can be unit-tested.
abstract class DeviceCapabilityChecker {
  /// Returns total device RAM in megabytes, or `null` if unavailable.
  Future<int?> getTotalRamMb();

  /// Returns free storage space in bytes for [directoryPath], or `null` if unknown.
  Future<int?> getFreeStorageBytes(String directoryPath);
}

class PlatformDeviceCapabilityChecker implements DeviceCapabilityChecker {
  const PlatformDeviceCapabilityChecker();

  @override
  Future<int?> getTotalRamMb() async {
    try {
      if (Platform.isAndroid || Platform.isLinux) {
        final meminfo = File('/proc/meminfo');
        if (await meminfo.exists()) {
          final contents = await meminfo.readAsString();
          final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(contents);
          if (match != null) {
            final kb = int.tryParse(match.group(1)!);
            if (kb != null) {
              return kb ~/ 1024;
            }
          }
        }
      }
      if (Platform.isMacOS || Platform.isIOS) {
        final result = await Process.run('sysctl', const ['-n', 'hw.memsize']);
        if (result.exitCode == 0) {
          final bytes = int.tryParse(result.stdout.toString().trim());
          if (bytes != null) {
            return bytes ~/ (1024 * 1024);
          }
        }
      }
    } catch (_) {
      // Fall through to null when platform probe is unavailable.
    }
    return null;
  }

  @override
  Future<int?> getFreeStorageBytes(String directoryPath) async {
    try {
      final dir = Directory(directoryPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (!Platform.isWindows) {
        final result = await Process.run('df', ['-k', directoryPath]);
        if (result.exitCode == 0) {
          final lines = result.stdout
              .toString()
              .trim()
              .split('\n')
              .where((l) => l.trim().isNotEmpty)
              .toList();
          if (lines.length >= 2) {
            final cols = lines.last.trim().split(RegExp(r'\s+'));
            if (cols.length >= 4) {
              final availKb = int.tryParse(cols[3]);
              if (availKb != null) {
                return availKb * 1024;
              }
            }
          }
        }
      }
    } catch (_) {
      // Fall through to null when unavailable.
    }
    return null;
  }
}
