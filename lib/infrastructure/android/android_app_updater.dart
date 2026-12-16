import 'package:flutter/services.dart';

import '../../domain/ports/app_updater_port.dart';
import 'github_releases.dart';

class AndroidAppUpdater implements IAppUpdater {
  AndroidAppUpdater({GitHubReleases? releases})
      : _releases = releases ?? GitHubReleases();

  static const _channel =
      MethodChannel('com.example.media_downloader/app_update');
  static const _progress =
      EventChannel('com.example.media_downloader/app_update_progress');

  final GitHubReleases _releases;

  @override
  Future<UpdateCheck> check() async {
    final device =
        await _channel.invokeMapMethod<String, dynamic>('deviceInfo');
    final installed = AppVersion.tryParse(device?['version'] as String? ?? '');
    if (installed == null) {
      throw const AppUpdateException('No se pudo leer la versión instalada.');
    }

    final abis = (device?['abis'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();
    final latest = await _releases.latest(abis);
    return UpdateCheck(
        installed: installed,
        update: latest != null && latest.version.compareTo(installed) > 0
            ? latest
            : null);
  }

  @override
  Future<UpdateInstallResult> install(AppUpdate update,
      {required void Function(double) onProgress}) async {
    final sha256 = await _releases.checksumFor(update);
    final subscription = _progress.receiveBroadcastStream().listen((value) {
      if (value is int) onProgress(value / 100);
    });
    try {
      final result = await _channel.invokeMethod<String>('install', {
        'version': update.version.toString(),
        'tag': update.tag,
        'apkName': update.apkName,
        'sha256': sha256,
      });
      return switch (result) {
        'installerOpened' => UpdateInstallResult.installerOpened,
        'permissionRequired' => UpdateInstallResult.permissionRequired,
        _ => throw const AppUpdateException(
            'Android no pudo abrir el instalador.'),
      };
    } on PlatformException catch (error) {
      throw AppUpdateException(
          error.message ?? 'Android no pudo preparar la actualización.');
    } finally {
      await subscription.cancel();
    }
  }
}
