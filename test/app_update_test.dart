import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_downloader/core/theme/app_theme.dart';
import 'package:media_downloader/domain/ports/app_updater_port.dart';
import 'package:media_downloader/infrastructure/android/android_app_updater.dart';
import 'package:media_downloader/infrastructure/android/github_releases.dart';
import 'package:media_downloader/presentation/controllers/app_update_controller.dart';
import 'package:media_downloader/presentation/controllers/download_folders_controller.dart';
import 'package:media_downloader/presentation/widgets/settings_sheet.dart';

const _updateChannel = MethodChannel('com.example.media_downloader/app_update');
const _progressChannel =
    MethodChannel('com.example.media_downloader/app_update_progress');
final _sha = List.filled(64, 'a').join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(_updateChannel, null);
    messenger.setMockMethodCallHandler(_progressChannel, null);
  });

  test('salta de 1.0.0 a 3.0.0 y solicita instalar solo ese APK', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_progressChannel, (_) async => null);
    messenger.setMockMethodCallHandler(_updateChannel, (call) async {
      calls.add(call);
      if (call.method == 'deviceInfo') return _device('1.0.0');
      return 'installerOpened';
    });
    final updater = AndroidAppUpdater(
        releases: _releases([
      _release('v2.0.0', assets: [_apk('2.0.0')]),
      _release('v5.0.0', prerelease: true, assets: [_apk('5.0.0')]),
      _release('v3.0.0', notes: '## Mejoras de audio', assets: [_apk('3.0.0')]),
      _release('v4.0.0', draft: true, assets: [_apk('4.0.0')]),
    ]));

    final check = await updater.check();
    expect(check.installed.toString(), '1.0.0');
    expect(check.update?.version.toString(), '3.0.0');
    expect(check.latestRelease?.notes, '## Mejoras de audio');
    expect(await updater.install(check.update!, onProgress: (_) {}),
        UpdateInstallResult.installerOpened);
    expect(calls.map((call) => call.method), ['deviceInfo', 'install']);
    expect(calls.last.arguments, {
      'version': '3.0.0',
      'tag': 'v3.0.0',
      'apkName': 'MediaDownloader-3.0.0-Android-arm64.apk',
      'sha256': _sha,
    });
  });

  test('compara números de versión y no baja a un APK de un release anterior',
      () async {
    final releases = _releases([
      _release('v1.9.0', assets: [_apk('1.9.0')]),
      _release('v1.10.0', assets: [_apk('1.10.0', abi: 'x86_64')]),
    ]);
    final latest = await releases.latest(['arm64-v8a']);
    expect(latest?.version.toString(), '1.10.0');
    expect(latest?.apkName, isNull);
  });

  test('busca en las páginas siguientes del listado de GitHub', () async {
    final pages = <String?>[];
    final releases = GitHubReleases(
        createClient: () => MockClient((request) async {
              final page = request.url.queryParameters['page'];
              pages.add(page);
              final rows = page == '1'
                  ? List.generate(100, (_) => _release('v1.0.0'))
                  : [
                      _release('v2.0.0', assets: [_apk('2.0.0')])
                    ];
              return http.Response(jsonEncode(rows), 200);
            }));
    expect((await releases.latest(['arm64-v8a']))?.version.toString(), '2.0.0');
    expect(pages, ['1', '2']);
  });

  test('reconoce el tag histórico y lee solo la suma que corresponde al APK',
      () async {
    const apkName = 'MediaDownloader-1.1.0-Android-arm64.apk';
    final releases = _releases([
      _release('Release-new-version', assets: [
        _apk('1.1.0', hasDigest: false),
        {'name': 'SHA256SUMS.txt', 'state': 'uploaded'},
      ]),
    ],
        checksums:
            '${List.filled(64, 'b').join()}  otro.apk\n${_sha.toUpperCase()} *$apkName\n');
    final latest = await releases.latest(['arm64-v8a']);
    expect(latest?.version.toString(), '1.1.0');
    expect(await releases.checksumFor(latest!), _sha);
  });

  test('si el APK carece de una suma válida no llama al instalador', () async {
    messenger.setMockMethodCallHandler(_updateChannel, (call) async {
      expect(call.method, 'deviceInfo');
      return _device('1.2.0');
    });
    final updater = AndroidAppUpdater(
        releases: _releases([
      _release('v3.0.0', assets: [
        _apk('3.0.0', hasDigest: false),
        {'name': 'SHA256SUMS.txt', 'state': 'uploaded'},
      ]),
    ], checksums: '$_sha  otro.apk\n'));
    final check = await updater.check();
    await expectLater(updater.install(check.update!, onProgress: (_) {}),
        throwsA(isA<AppUpdateException>()));
  });

  test('la versión instalada no recibe la misma versión ni una anterior',
      () async {
    messenger.setMockMethodCallHandler(
        _updateChannel, (call) async => _device('1.3.0'));
    final updater = AndroidAppUpdater(
        releases: _releases([
      _release('v1.3.0', notes: '## Descarga de música', assets: [_apk('1.3.0')]),
      _release('v1.2.0', assets: [_apk('1.2.0')]),
    ]));
    final check = await updater.check();
    expect(check.update, isNull);
    expect(check.latestRelease?.notes, '## Descarga de música');
  });

  testWidgets('Actualizaciones resalta sus acciones y el modal muestra solo los cambios', (tester) async {
    final controller = AppUpdateController(_NotesUpdater(() async => const UpdateCheck(
          installed: AppVersion(1, 5, 1),
          latestRelease: AppUpdate(
            version: AppVersion(1, 5, 0),
            tag: 'v1.5.0',
            notes: '''## Cambios de Android

- **Abrir carpeta** desde la notificación.

| Cambio | Detalle |
| --- | --- |
| Formatos | Audio compatible |

```text
### Archivos
Ejemplo de código visible
```

### Instalación ###

Descarga e instala el APK manualmente.

#### Requisitos

Este requisito pertenece a la instalación.

### Archivos

| Archivo | Uso |
| --- | --- |
| `MediaDownloader-1.5.0-Android-arm64.apk` | Android de 64 bits |

### Correcciones

Las demás mejoras siguen visibles.
''',
          ),
        )));
    await controller.check();
    await _showSettings(tester, controller);

    final installed = tester.widget<Text>(find.text('Versión instalada 1.5.1'));
    final notesButton = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.priority_high_rounded));
    final searchButton = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Buscar actualizaciones'));
    expect(installed.style?.color, Colors.white);
    expect(notesButton.style?.foregroundColor?.resolve({}), const Color(0xFFFFCB6B));
    expect(searchButton.style?.foregroundColor?.resolve({}), const Color(0xFFDAB5FF));

    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byTooltip('Ver novedades'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(find.text('Versión 1.5.0'), findsOneWidget);
    expect(find.text('Cambios de Android', findRichText: true), findsOneWidget);
    expect(find.textContaining('Abrir carpeta desde la notificación.', findRichText: true), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.byType(Table)), findsOneWidget);
    expect(find.textContaining('Ejemplo de código visible', findRichText: true), findsOneWidget);
    expect(find.text('Correcciones', findRichText: true), findsOneWidget);
    expect(find.textContaining('Descarga e instala el APK', findRichText: true), findsNothing);
    expect(find.text('Requisitos', findRichText: true), findsNothing);
    expect(find.textContaining('MediaDownloader-1.5.0-Android-arm64.apk', findRichText: true), findsNothing);
    expect(find.textContaining('**Abrir carpeta**', findRichText: true), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.text('Versión instalada 1.5.1'), findsOneWidget);
  });

  testWidgets('las notas se pueden volver a consultar si GitHub falla', (tester) async {
    var checks = 0;
    final controller = AppUpdateController(_NotesUpdater(() async {
      if (checks++ == 0) throw const AppUpdateException('Sin conexión');
      return const UpdateCheck(
        installed: AppVersion(1, 5, 0),
        latestRelease: AppUpdate(version: AppVersion(1, 5, 0), tag: 'v1.5.0', notes: 'Notas recuperadas.'),
      );
    }));
    await _showSettings(tester, controller);
    await tester.tap(find.byTooltip('Ver novedades'));
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Sin conexión')), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Notas recuperadas.', findRichText: true), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
  });
}

Map<String, dynamic> _device(String version) => {
      'version': version,
      'abis': ['arm64-v8a', 'armeabi-v7a']
    };

Map<String, dynamic> _release(
  String tag, {
  bool draft = false,
  bool prerelease = false,
  String? notes,
  List<Map<String, dynamic>> assets = const [],
}) =>
    {
      'tag_name': tag,
      'draft': draft,
      'prerelease': prerelease,
      'body': notes,
      'assets': assets
    };

Map<String, dynamic> _apk(String version,
        {String abi = 'arm64', bool hasDigest = true}) =>
    {
      'name': 'MediaDownloader-$version-Android-$abi.apk',
      'state': 'uploaded',
      if (hasDigest) 'digest': 'sha256:$_sha',
    };

GitHubReleases _releases(List<Map<String, dynamic>> rows,
        {String checksums = ''}) =>
    GitHubReleases(
      createClient: () => MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          return http.Response(jsonEncode(rows), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        expect(request.url.path, endsWith('/SHA256SUMS.txt'));
        return http.Response(checksums, 200);
      }),
    );

class _NotesUpdater implements IAppUpdater {
  const _NotesUpdater(this._check);

  final Future<UpdateCheck> Function() _check;

  @override
  Future<UpdateCheck> check() => _check();

  @override
  Future<UpdateInstallResult> install(AppUpdate update, {required void Function(double) onProgress}) {
    throw UnimplementedError();
  }
}

Future<void> _showSettings(WidgetTester tester, AppUpdateController updates) async {
  final folders = DownloadFoldersController();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(folders.dispose);
  addTearDown(updates.dispose);

  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSettingsSheet(context, folders: folders, updates: updates),
          child: const Text('Abrir ajustes'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Abrir ajustes'));
  await tester.pumpAndSettle();
}
