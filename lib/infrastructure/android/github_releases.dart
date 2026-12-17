import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/ports/app_updater_port.dart';

class GitHubReleases {
  GitHubReleases({http.Client Function()? createClient})
      : _createClient = createClient ?? http.Client.new;

  static const _repository = 'JesusC1755/Descargas_Multimedia';
  static const _pageSize = 100;
  static const _checksums = 'SHA256SUMS.txt';
  static final _tagPattern = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]*$');
  static final _apkPattern = RegExp(
    r'^MediaDownloader-(\d+\.\d+\.\d+)-Android-(arm64|arm64-v8a|armeabi-v7a|x86|x86_64|universal)\.apk$',
  );
  static final _digest = RegExp(r'^sha256:([0-9a-fA-F]{64})$');
  static final _checksumLine = RegExp(r'^([0-9a-fA-F]{64})[ \t]+\*?(.+)$');

  final http.Client Function() _createClient;

  Future<AppUpdate?> latest(List<String> supportedAbis) async {
    final client = _createClient();
    try {
      AppUpdate? latest;
      for (var page = 1;; page++) {
        final uri =
            Uri.https('api.github.com', '/repos/$_repository/releases', {
          'per_page': '$_pageSize',
          'page': '$page',
        });
        final response =
            await _get(client, uri, accept: 'application/vnd.github+json');
        final releases = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
        for (final release in releases.whereType<Map<String, dynamic>>()) {
          final candidate = _parse(release, supportedAbis);
          if (candidate != null &&
              (latest == null ||
                  candidate.version.compareTo(latest.version) > 0)) {
            latest = candidate;
          }
        }
        if (releases.length < _pageSize) return latest;
      }
    } finally {
      client.close();
    }
  }

  Future<String> checksumFor(AppUpdate update) async {
    if (update.sha256 case final sha256?) return sha256;
    if (update.hasChecksums) {
      final client = _createClient();
      try {
        final uri = Uri.https('github.com',
            '/$_repository/releases/download/${update.tag}/$_checksums');
        final response = await _get(client, uri);
        for (final line in const LineSplitter().convert(response.body)) {
          final match = _checksumLine.firstMatch(line.trim());
          if (match != null && match[2] == update.apkName) {
            return match[1]!.toLowerCase();
          }
        }
      } finally {
        client.close();
      }
    }
    throw const AppUpdateException(
        'La versión publicada no incluye una suma SHA-256 para este APK.');
  }

  AppUpdate? _parse(Map<String, dynamic> release, List<String> supportedAbis) {
    if (release['draft'] != false || release['prerelease'] != false) {
      return null;
    }
    final tag = release['tag_name'];
    if (tag is! String || !_tagPattern.hasMatch(tag)) return null;
    final assets = (release['assets'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    final apkMatches =
        <({Map<String, dynamic> asset, AppVersion version, String abi})>[];
    for (final asset in assets) {
      final name = asset['name'];
      if (name is! String || asset['state'] != 'uploaded') continue;
      final match = _apkPattern.firstMatch(name);
      if (match == null) continue;
      final version = AppVersion.tryParse(match[1]!);
      if (version != null) {
        apkMatches.add((
          asset: asset,
          version: version,
          abi: match[2] == 'arm64' ? 'arm64-v8a' : match[2]!
        ));
      }
    }

    // El release histórico de la 1.1.0 usó una etiqueta sin número de versión.
    final version = AppVersion.tryParse(tag) ??
        (apkMatches.length == 1 ? apkMatches.single.version : null);
    if (version == null) return null;
    final body = release['body'];
    final notes = body is String && body.trim().isNotEmpty ? body.trim() : null;
    final matchingVersion =
        apkMatches.where((apk) => apk.version.compareTo(version) == 0);
    for (final abi in [...supportedAbis, 'universal']) {
      for (final apk in matchingVersion.where((apk) => apk.abi == abi)) {
        return AppUpdate(
          version: version,
          tag: tag,
          notes: notes,
          apkName: apk.asset['name'] as String,
          sha256: _digest
              .firstMatch(apk.asset['digest']?.toString() ?? '')?[1]
              ?.toLowerCase(),
          hasChecksums: assets.any((asset) =>
              asset['name'] == _checksums && asset['state'] == 'uploaded'),
        );
      }
    }
    return AppUpdate(version: version, tag: tag, notes: notes);
  }

  Future<http.Response> _get(http.Client client, Uri uri,
      {String? accept}) async {
    final response = await client.get(uri, headers: {
      'User-Agent': 'MediaDownloader',
      if (accept != null) 'Accept': accept,
    }).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw AppUpdateException(
          'GitHub no respondió correctamente (HTTP ${response.statusCode}).');
    }
    return response;
  }
}
