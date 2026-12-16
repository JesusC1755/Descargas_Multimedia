import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_downloader/domain/ports/app_updater_port.dart';
import 'package:media_downloader/infrastructure/android/android_app_updater.dart';
import 'package:media_downloader/infrastructure/android/github_releases.dart';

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
      _release('v3.0.0', assets: [_apk('3.0.0')]),
      _release('v4.0.0', draft: true, assets: [_apk('4.0.0')]),
    ]));

    final check = await updater.check();
    expect(check.installed.toString(), '1.0.0');
    expect(check.update?.version.toString(), '3.0.0');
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
      _release('v1.3.0', assets: [_apk('1.3.0')]),
      _release('v1.2.0', assets: [_apk('1.2.0')]),
    ]));
    expect((await updater.check()).update, isNull);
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
  List<Map<String, dynamic>> assets = const [],
}) =>
    {
      'tag_name': tag,
      'draft': draft,
      'prerelease': prerelease,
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
          return http.Response(jsonEncode(rows), 200);
        }
        expect(request.url.path, endsWith('/SHA256SUMS.txt'));
        return http.Response(checksums, 200);
      }),
    );
