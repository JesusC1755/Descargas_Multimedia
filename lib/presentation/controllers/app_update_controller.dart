import 'package:flutter/foundation.dart';

import '../../core/logging/app_logger.dart';
import '../../domain/ports/app_updater_port.dart';

enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  incompatible,
  downloading,
  needsPermission,
  ready,
  error
}

class AppUpdateController extends ChangeNotifier {
  AppUpdateController(this._updater);

  final IAppUpdater _updater;

  AppUpdateStatus _status = AppUpdateStatus.idle;
  AppVersion? _installed;
  AppUpdate? _latestRelease;
  AppUpdate? _update;
  String? _error;
  double? _progress;
  bool _disposed = false;

  AppUpdateStatus get status => _status;
  AppVersion? get installed => _installed;
  AppUpdate? get latestRelease => _latestRelease;
  AppVersion? get latest => _update?.version;
  String? get error => _error;
  double? get progress => _progress;
  bool get hasUpdate => _update?.apkName != null;
  bool get isBusy =>
      _status == AppUpdateStatus.checking ||
      _status == AppUpdateStatus.downloading;

  Future<void> check() async {
    if (isBusy || _disposed) return;
    _update = null;
    _error = null;
    _progress = null;
    _setStatus(AppUpdateStatus.checking);
    try {
      final check = await _updater.check();
      _installed = check.installed;
      _latestRelease = check.latestRelease;
      _update = check.update;
      _setStatus(switch (check.update) {
        null => AppUpdateStatus.upToDate,
        AppUpdate(apkName: null) => AppUpdateStatus.incompatible,
        _ => AppUpdateStatus.available,
      });
    } catch (error, stack) {
      talker.error('No se pudo buscar actualizaciones', error, stack);
      _error = error is AppUpdateException
          ? error.message
          : 'No se pudo consultar GitHub. Vuelve a intentarlo.';
      _setStatus(AppUpdateStatus.error);
    }
  }

  Future<void> install() async {
    final update = _update;
    if (update == null || update.apkName == null || isBusy || _disposed) return;
    _progress = null;
    _error = null;
    _setStatus(AppUpdateStatus.downloading);
    try {
      final result = await _updater.install(update, onProgress: (progress) {
        _progress = progress;
        if (!_disposed) notifyListeners();
      });
      _setStatus(result == UpdateInstallResult.permissionRequired
          ? AppUpdateStatus.needsPermission
          : AppUpdateStatus.ready);
    } catch (error, stack) {
      talker.error('No se pudo preparar la actualización', error, stack);
      _error = error is AppUpdateException
          ? error.message
          : 'No se pudo preparar el APK. Vuelve a intentarlo.';
      _setStatus(AppUpdateStatus.error);
    }
  }

  void _setStatus(AppUpdateStatus status) {
    _status = status;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
