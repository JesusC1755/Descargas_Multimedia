import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../domain/models/stream_option.dart';
import '../../infrastructure/android/device_permissions.dart';
import '../controllers/app_update_controller.dart';
import '../controllers/download_folders_controller.dart';

/// Hoja de ajustes: carpetas de descarga de video y audio y, en Android, permisos.
Future<void> showSettingsSheet(
  BuildContext context, {
  required DownloadFoldersController folders,
  AppUpdateController? updates,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14141E),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _SettingsSheet(folders: folders, updates: updates),
  );
}

class _SettingsSheet extends StatelessWidget {
  final DownloadFoldersController folders;
  final AppUpdateController? updates;

  const _SettingsSheet({required this.folders, this.updates});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'Ajustes',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
            ),
            const SizedBox(height: 20),
            if (updates case final controller?) ...[
              _UpdatesSection(updates: controller),
              const SizedBox(height: 24),
            ],
            SettingsSection(
              title: 'Carpetas de descarga',
              children: [
                for (final type in const [StreamType.audioOnly, StreamType.video])
                  ListenableBuilder(
                    listenable: folders,
                    builder: (context, _) => _FolderRow(type: type, folders: folders),
                  ),
              ],
            ),
            if (Platform.isAndroid) ...[
              const SizedBox(height: 24),
              const _PermissionsSection(),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpdatesSection extends StatelessWidget {
  const _UpdatesSection({required this.updates});

  static const _notesAccent = Color(0xFFFFCB6B);
  static const _searchAccent = Color(0xFFDAB5FF);

  final AppUpdateController updates;

  void _openNotes(BuildContext context) {
    if (updates.latestRelease == null &&
        (updates.status == AppUpdateStatus.idle || updates.status == AppUpdateStatus.error)) {
      updates.check();
    }
    showDialog<void>(
      context: context,
      builder: (_) => _UpdateNotesDialog(updates: updates),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final status = updates.status;
        final installed = updates.installed;
        final latest = updates.latest;
        final message = switch (status) {
          AppUpdateStatus.idle => 'Consulta las versiones publicadas en GitHub.',
          AppUpdateStatus.checking => 'Buscando actualizaciones…',
          AppUpdateStatus.upToDate => 'Ya tienes la última versión disponible.',
          AppUpdateStatus.available => 'Versión $latest disponible.',
          AppUpdateStatus.incompatible => 'La versión $latest no incluye un APK compatible con este teléfono.',
          AppUpdateStatus.downloading => switch (updates.progress) {
            null => 'Preparando la actualización…',
            final progress when progress < 1 => 'Descargando $latest (${(progress * 100).round()} %)…',
            _ => 'Verificando el APK…',
          },
          AppUpdateStatus.needsPermission => 'Permite instalar apps desde Media Downloader y vuelve a tocar Instalar.',
          AppUpdateStatus.ready => 'APK listo para instalar.',
          AppUpdateStatus.error => updates.error!,
        };
        return SettingsSection(
          title: 'Actualizaciones',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (installed != null) ...[
                              Text(
                                'Versión instalada $installed',
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            Text(message, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        tooltip: 'Ver novedades',
                        iconSize: 18,
                        icon: const Icon(Icons.priority_high_rounded),
                        style: IconButton.styleFrom(
                          foregroundColor: _notesAccent,
                          backgroundColor: _notesAccent.withValues(alpha: 0.15),
                          side: BorderSide(color: _notesAccent.withValues(alpha: 0.55)),
                        ),
                        onPressed: () => _openNotes(context),
                      ),
                    ],
                  ),
                  if (updates.isBusy) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: updates.progress),
                  ] else
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: updates.check,
                          style: TextButton.styleFrom(
                            foregroundColor: _searchAccent,
                            backgroundColor: _searchAccent.withValues(alpha: 0.10),
                            textStyle: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          child: const Text('Buscar actualizaciones'),
                        ),
                        if (updates.hasUpdate)
                          FilledButton(
                            onPressed: updates.install,
                            child: Text(
                              status == AppUpdateStatus.ready || status == AppUpdateStatus.needsPermission
                                  ? 'Instalar'
                                  : 'Actualizar a $latest',
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UpdateNotesDialog extends StatelessWidget {
  const _UpdateNotesDialog({required this.updates});

  static final _heading = RegExp(r'^ {0,3}(#{1,6})[ \t]+(.+?)(?:[ \t]+#+)?[ \t]*$');
  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static const _packageSections = {
    'instalación', 'instalacion', 'archivos', 'descargas', 'comprobar los archivos',
    'installation', 'files', 'assets', 'downloads', 'checksums',
  };

  final AppUpdateController updates;

  // Conserva el formato y omite solo las secciones de distribución del release.
  static String _highlights(String markdown) {
    final visible = StringBuffer();
    String? openFence;
    int? hiddenLevel;
    for (final line in const LineSplitter().convert(markdown)) {
      final fence = _fence.firstMatch(line);
      if (fence != null) {
        final marker = fence[1]!;
        if (openFence == null) {
          openFence = marker;
        } else if (marker.startsWith(openFence) && fence[2]!.trim().isEmpty) {
          openFence = null;
        }
      } else if (openFence == null) {
        final heading = _heading.firstMatch(line);
        if (heading != null) {
          final level = heading[1]!.length;
          if (hiddenLevel == null || level <= hiddenLevel) {
            final title = heading[2]!.trim().replaceFirst(RegExp(r':$'), '').trim().toLowerCase();
            hiddenLevel = _packageSections.contains(title) ? level : null;
          }
        }
      }
      if (hiddenLevel == null) visible.writeln(line);
    }
    return visible.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final theme = Theme.of(context);
        final release = updates.latestRelease;
        final highlights = _highlights(release?.notes ?? '');
        final status = updates.status;
        return AlertDialog(
          title: const Text('Novedades'),
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (release != null) ...[
                  Text('Versión ${release.version}', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 12),
                ],
                if (highlights.isNotEmpty)
                  SelectionArea(
                    child: MarkdownBody(
                      data: highlights,
                      fitContent: false,
                      imageBuilder: (_, title, alt) => Text(alt ?? title ?? ''),
                      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                        p: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                        a: theme.textTheme.bodyMedium,
                        tableBody: theme.textTheme.bodySmall,
                      ),
                    ),
                  )
                else if (release == null && status == AppUpdateStatus.checking)
                  const LinearProgressIndicator(semanticsLabel: 'Cargando novedades')
                else
                  Text(
                    release == null && status == AppUpdateStatus.error
                        ? updates.error!
                        : 'Las novedades aparecerán aquí cuando haya notas publicadas en GitHub.',
                  ),
              ],
            ),
          ),
          actions: [
            if (release == null && status == AppUpdateStatus.error)
              TextButton(onPressed: updates.check, child: const Text('Reintentar')),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar')),
          ],
        );
      },
    );
  }
}

/// Grupo de filas con título, como en los ajustes del sistema.
class SettingsSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const SettingsSection({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: Color(0xFFA855F7),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Icono con fondo tonal de las filas de ajustes.
class SettingsIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const SettingsIcon({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}

class _FolderRow extends StatelessWidget {
  final StreamType type;
  final DownloadFoldersController folders;

  const _FolderRow({required this.type, required this.folders});

  @override
  Widget build(BuildContext context) {
    final isAudio = type == StreamType.audioOnly;
    final destination = folders.of(type);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Row(
        children: [
          SettingsIcon(
            icon: isAudio ? Icons.music_note_rounded : Icons.videocam_rounded,
            color: isAudio ? const Color(0xFF34D399) : const Color(0xFF818CF8),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAudio ? 'Carpeta de audio' : 'Carpeta de video',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  destination?.displayPath ?? '…',
                  style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFF94A3B8)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Abrir carpeta',
            icon: const Icon(Icons.open_in_new_rounded, size: 20, color: Color(0xFF94A3B8)),
            onPressed: destination == null ? null : () => _open(context),
          ),
          IconButton(
            tooltip: 'Cambiar carpeta',
            icon: const Icon(Icons.edit_rounded, size: 20, color: Color(0xFFA855F7)),
            onPressed: destination == null ? null : () => folders.pick(type),
          ),
          if (destination != null && !folders.isDefault(type))
            IconButton(
              tooltip: 'Usar la carpeta predeterminada',
              icon: const Icon(Icons.restore_rounded, size: 20, color: Color(0xFF94A3B8)),
              onPressed: () => folders.reset(type),
            ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await folders.open(type)) {
      messenger.showSnackBar(const SnackBar(content: Text('No se encontró un explorador de archivos compatible.')));
    }
  }
}

/// Estado de los permisos de Android; se actualiza al volver de los ajustes del sistema.
class _PermissionsSection extends StatefulWidget {
  const _PermissionsSection();

  @override
  State<_PermissionsSection> createState() => _PermissionsSectionState();
}

class _PermissionsSectionState extends State<_PermissionsSection> {
  late final AppLifecycleListener _lifecycle;
  Map<AppPermission, PermissionState> _status = const {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final status = await DevicePermissions.status();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _request(AppPermission permission) async {
    await DevicePermissions.request(permission, openSettings: true);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Permisos',
      children: [
        // Solo Android 7–9: desde Android 10 se guarda sin permiso de almacenamiento.
        if (_status[AppPermission.storage] case PermissionState.granted || PermissionState.denied)
          _row(
            AppPermission.storage,
            icon: Icons.verified_user_rounded,
            title: 'Permiso de almacenamiento',
            granted: 'Concedido · Lectura y escritura lista',
            denied: 'Toca para permitir guardar en Descargas',
          ),
        _row(
          AppPermission.notifications,
          icon: Icons.notifications_rounded,
          title: 'Notificaciones',
          granted: 'Activadas · Progreso de las descargas',
          denied: 'Toca para ver el progreso en la barra',
        ),
        _row(
          AppPermission.battery,
          icon: Icons.battery_charging_full_rounded,
          title: 'Segundo plano (batería)',
          granted: 'Sin restricciones · Las descargas no se cortan',
          denied: 'Toca para evitar cierres en segundo plano',
        ),
      ],
    );
  }

  Widget _row(
    AppPermission permission, {
    required IconData icon,
    required String title,
    required String granted,
    required String denied,
  }) {
    final state = _status[permission];
    final color = switch (state) {
      null => const Color(0xFF94A3B8),
      PermissionState.denied => const Color(0xFFFBBF24),
      _ => const Color(0xFF34D399),
    };
    final subtitle = switch (state) {
      null => '…',
      PermissionState.denied => denied,
      _ => granted,
    };

    return InkWell(
      onTap: state == PermissionState.denied ? () => _request(permission) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            SettingsIcon(icon: icon, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: color)),
                ],
              ),
            ),
            if (state == PermissionState.denied) const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }
}
