import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const clientId = String.fromEnvironment('GITHUB_CLIENT_ID');
const _store = FlutterSecureStorage();
const _workflow = '.github/workflows/pocketbuild.yml';

const _yaml = r'''
name: PocketBuild
run-name: PocketBuild ${{ inputs.request_id }}
on:
  workflow_dispatch:
    inputs:
      request_id:
        required: true
permissions:
  contents: read
jobs:
  apk:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: 17
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
      - uses: actions/cache@v4
        with:
          path: ~/.android/debug.keystore
          key: pocketbuild-debug-key
      - run: if [ ! -d android ]; then flutter create --platforms android .; fi
      - run: flutter pub get
      - run: flutter build apk --debug
      - uses: actions/upload-artifact@v4
        with:
          name: apk
          path: build/app/outputs/flutter-apk/app-debug.apk
          retention-days: 1
''';

class ApiError implements Exception {
  ApiError(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => message;
}

class GitHub {
  String? token;

  Future<void> load() async => token = await _store.read(key: 'token');
  Future<void> signOut() async {
    token = null;
    await _store.delete(key: 'token');
  }

  Future<Map<String, dynamic>> _form(String url, Map<String, String> body) async {
    final r = await http.post(Uri.parse(url),
        headers: {'Accept': 'application/json'}, body: body);
    return jsonDecode(r.body);
  }

  Future<Map<String, dynamic>> startLogin() async {
    final d = await _form('https://github.com/login/device/code',
        {'client_id': clientId, 'scope': 'repo workflow'});
    if (d['device_code'] == null) {
      throw ApiError(0, d['error_description'] ?? 'Check your Client ID and Device Flow setting.');
    }
    return d;
  }

  Future<void> finishLogin(Map<String, dynamic> d, bool Function() alive) async {
    var wait = d['interval'] as int? ?? 5;
    while (alive()) {
      await Future.delayed(Duration(seconds: wait));
      final Map<String, dynamic> r;
      try {
        r = await _form('https://github.com/login/oauth/access_token', {
          'client_id': clientId,
          'device_code': d['device_code'],
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
      } on http.ClientException {
        continue;
      } on SocketException {
        continue;
      }
      if (r['access_token'] != null) {
        token = r['access_token'];
        await _store.write(key: 'token', value: token);
        return;
      }
      if (r['error'] == 'slow_down') {
        wait += 5;
      } else if (r['error'] != 'authorization_pending') {
        throw ApiError(0, r['error_description'] ?? 'Sign-in failed. Try again.');
      }
    }
  }

  Map<String, String> get _headers => {
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
      };

  Future<dynamic> _api(String method, String path, [Object? body]) async {
    final q = http.Request(method, Uri.parse('https://api.github.com$path'))
      ..headers.addAll(_headers);
    if (body != null) q.body = jsonEncode(body);
    final r = await http.Response.fromStream(await q.send());
    final data = r.body.isEmpty ? null : jsonDecode(r.body);
    if (r.statusCode >= 300) {
      throw ApiError(r.statusCode, '${data?['message'] ?? 'Request failed'} (${r.statusCode})');
    }
    return data;
  }

  Future<List> repos() async =>
      await _api('GET', '/user/repos?sort=updated&per_page=100');

  Future<void> addWorkflow(String repo) async {
    try {
      await _api('GET', '/repos/$repo/contents/$_workflow');
    } on ApiError catch (e) {
      if (e.code != 404) rethrow;
      await _api('PUT', '/repos/$repo/contents/$_workflow', {
        'message': 'Add PocketBuild workflow',
        'content': base64Encode(utf8.encode(_yaml)),
      });
    }
  }

  /// Starts a build and returns the request id used to find its run.
  Future<String> dispatch(String repo, String branch) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    for (var i = 0;; i++) {
      try {
        await _api('POST', '/repos/$repo/actions/workflows/pocketbuild.yml/dispatches', {
          'ref': branch,
          'inputs': {'request_id': id},
        });
        return id;
      } on ApiError catch (e) {
        // A new workflow takes a few seconds to register.
        if (i >= 5 || (e.code != 404 && e.code != 422)) rethrow;
        await Future.delayed(const Duration(seconds: 4));
      }
    }
  }

  Future<Map?> findRun(String repo, String id) async {
    final d = await _api('GET',
        '/repos/$repo/actions/workflows/pocketbuild.yml/runs?event=workflow_dispatch&per_page=10');
    for (final run in d['workflow_runs']) {
      if (run['display_title'] == 'PocketBuild $id') return run;
    }
    return null;
  }

  Future<String> downloadApk(String repo, int runId) async {
    final d = await _api('GET', '/repos/$repo/actions/runs/$runId/artifacts');
    if ((d['artifacts'] as List).isEmpty) throw ApiError(0, 'No APK found. It may have expired.');
    // Follow the redirect by hand so the token is not sent to file storage.
    final q = http.Request('GET', Uri.parse(d['artifacts'][0]['archive_download_url']))
      ..headers.addAll(_headers)
      ..followRedirects = false;
    final first = await q.send();
    final location = first.headers['location'];
    if (location == null) throw ApiError(first.statusCode, 'Download failed (${first.statusCode})');
    final zip = await http.get(Uri.parse(location));
    if (zip.statusCode != 200) throw ApiError(zip.statusCode, 'Download failed (${zip.statusCode})');
    final apk = ZipDecoder().decodeBytes(zip.bodyBytes).files.firstWhere((f) => f.name.endsWith('.apk'));
    final file = File('${(await getTemporaryDirectory()).path}/build-$runId.apk');
    await file.writeAsBytes(apk.content as List<int>);
    return file.path;
  }
}
