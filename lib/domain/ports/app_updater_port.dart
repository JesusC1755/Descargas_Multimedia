class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static final _pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$');

  static AppVersion? tryParse(String value) {
    final match = _pattern.firstMatch(value);
    if (match == null) return null;
    final major = int.tryParse(match[1]!);
    final minor = int.tryParse(match[2]!);
    final patch = int.tryParse(match[3]!);
    if (major == null || minor == null || patch == null) return null;
    return AppVersion(major, minor, patch);
  }

  @override
  int compareTo(AppVersion other) {
    final byMajor = major.compareTo(other.major);
    if (byMajor != 0) return byMajor;
    final byMinor = minor.compareTo(other.minor);
    return byMinor != 0 ? byMinor : patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

class AppUpdate {
  const AppUpdate(
      {required this.version,
      required this.tag,
      this.notes,
      this.apkName,
      this.sha256,
      this.hasChecksums = false});

  final AppVersion version;
  final String tag;
  final String? notes;
  final String? apkName;
  final String? sha256;
  final bool hasChecksums;
}

class UpdateCheck {
  const UpdateCheck({required this.installed, required this.latestRelease});

  final AppVersion installed;
  final AppUpdate? latestRelease;

  AppUpdate? get update {
    final release = latestRelease;
    return release != null && release.version.compareTo(installed) > 0 ? release : null;
  }
}

enum UpdateInstallResult { installerOpened, permissionRequired }

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class IAppUpdater {
  Future<UpdateCheck> check();

  Future<UpdateInstallResult> install(AppUpdate update,
      {required void Function(double) onProgress});
}
