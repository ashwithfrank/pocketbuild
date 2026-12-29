import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pinenacl/x25519.dart';

const clientId = String.fromEnvironment('GITHUB_CLIENT_ID');
const _store = FlutterSecureStorage();
const _workflow = '.github/workflows/pocketbuild.yml';

const _yaml = r'''
# pocketbuild:3
name: PocketBuild
run-name: PocketBuild ${{ inputs.request_id }}
on:
  workflow_dispatch:
    inputs:
      request_id: {required: true}
      mode: {type: choice, options: [debug, release], default: debug}
      target: {type: choice, options: [android-arm64, android-arm, android-x64], default: android-arm64}
permissions:
  contents: write
jobs:
  apk:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: {distribution: temurin, java-version: 17}
      - uses: subosito/flutter-action@v2
        with: {channel: stable, cache: true}
      - uses: actions/cache@v4
        with:
          path: ~/.android/debug.keystore
          key: pocketbuild-debug-key
      - uses: actions/cache@v4
        with:
          path: |
            ~/.gradle/caches
            ~/.gradle/wrapper
          key: gradle-${{ hashFiles('pubspec.yaml', 'android/**/*.gradle*') }}
          restore-keys: gradle-
      - name: Create android folder once
        run: |
          [ -d android ] && exit 0
          flutter create --platforms android --project-name "$(awk '/^name:/{print $2; exit}' pubspec.yaml)" .
          APP_ID=$(grep '^APP_ID=' pocketbuild.env 2>/dev/null | cut -d= -f2- || true)
          LABEL=$(grep '^APP_LABEL=' pocketbuild.env 2>/dev/null | cut -d= -f2- || true)
          if [ -n "$APP_ID" ]; then sed -i -E "s/(applicationId *=? *)\"[^\"]*\"/\1\"$APP_ID\"/" android/app/build.gradle*; fi
          if [ -n "$LABEL" ]; then sed -i "s/android:label=\"[^\"]*\"/android:label=\"$LABEL\"/" android/app/src/main/AndroidManifest.xml; fi
          git config user.name github-actions
          git config user.email github-actions@users.noreply.github.com
          git add android
          git commit -m "Add android folder" && git push || echo "::warning::Could not push android folder"
      - run: flutter pub get
      - run: flutter build apk --${{ inputs.mode }} --target-platform ${{ inputs.target }}
      - name: Sign with your key
        if: inputs.mode == 'release'
        env:
          KS: ${{ secrets.POCKETBUILD_KEYSTORE }}
          KS_PASS: ${{ secrets.POCKETBUILD_KEY_PASSWORD }}
        run: |
          [ -z "$KS" ] && exit 0
          echo "$KS" | base64 -d > "$RUNNER_TEMP/key.p12"
          SIGNER=$(ls "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -1)
          "$SIGNER" sign --ks "$RUNNER_TEMP/key.p12" --ks-type pkcs12 --ks-key-alias upload --ks-pass env:KS_PASS --key-pass env:KS_PASS build/app/outputs/flutter-apk/app-release.apk
      - uses: actions/upload-artifact@v4
        with:
          name: apk
          path: build/app/outputs/flutter-apk/app-${{ inputs.mode }}.apk
          retention-days: 5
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
    final cache = await _cache;
    if (await cache.exists()) await cache.delete();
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

  Future<Map> user() async => await _api('GET', '/user');

  String _enc(String path) => path.split('/').map(Uri.encodeComponent).join('/');

  Future<List> tree(String repo, String branch) async {
    final d = await _api(
        'GET', '/repos/$repo/git/trees/${Uri.encodeComponent(branch)}?recursive=1');
    return (d['tree'] as List).where((e) => e['type'] == 'blob').toList();
  }

  Future<(String, String)> readFile(String repo, String path, String branch) async {
    final f = await _api('GET',
        '/repos/$repo/contents/${_enc(path)}?ref=${Uri.encodeQueryComponent(branch)}');
    if (f['encoding'] != 'base64') throw ApiError(0, 'This file is too large to edit.');
    try {
      final text = utf8.decode(base64Decode((f['content'] as String).replaceAll('\n', '')));
      return (text, f['sha'] as String);
    } on FormatException {
      throw ApiError(0, 'This is not a text file.');
    }
  }

  Future<String> commit(String repo, String path, String branch, String text, String sha,
      String message) async {
    final d = await _api('PUT', '/repos/$repo/contents/${_enc(path)}', {
      'message': message,
      'content': base64Encode(utf8.encode(text)),
      'sha': sha,
      'branch': branch,
    });
    return d['content']['sha'];
  }

  /// One atomic commit. It fails, rather than overwrites, if the branch moved.
  Future<void> commitTree(String repo, String branch, String message, List entries,
      [Map<String, String> expected = const {}]) async {
    final ref = 'heads/${_enc(branch)}';
    final head = (await _api('GET', '/repos/$repo/git/ref/$ref'))['object']['sha'];
    final base = (await _api('GET', '/repos/$repo/git/commits/$head'))['tree']['sha'];
    if (expected.isNotEmpty) {
      final now = {for (final f in await tree(repo, base)) f['path']: f['sha']};
      for (final x in expected.entries) {
        if (now[x.key] != x.value) {
          throw ApiError(409, '${x.key} changed on GitHub. Open it and discard or copy your draft.');
        }
      }
    }
    final t = await _api('POST', '/repos/$repo/git/trees', {'base_tree': base, 'tree': entries});
    final c = await _api('POST', '/repos/$repo/git/commits',
        {'message': message, 'tree': t['sha'], 'parents': [head]});
    await _api('PATCH', '/repos/$repo/git/refs/$ref', {'sha': c['sha']});
  }

  Future<Map> createRepo(String name, bool private) async => await _api(
      'POST', '/user/repos', {'name': name, 'private': private, 'auto_init': true});

  Future<void> saveRaw(String repo, String path, String branch, File to) async {
    final client = http.Client();
    try {
      final q = http.Request(
          'GET',
          Uri.parse(
              'https://api.github.com/repos/$repo/contents/${_enc(path)}?ref=${Uri.encodeQueryComponent(branch)}'))
        ..headers.addAll({..._headers, 'Accept': 'application/vnd.github.raw+json'});
      final r = await client.send(q);
      if (r.statusCode != 200) throw ApiError(r.statusCode, 'Could not open file (${r.statusCode})');
      await r.stream.pipe(to.openWrite());
    } finally {
      client.close();
    }
  }

  Future<File> get _cache async =>
      File('${(await getApplicationSupportDirectory()).path}/repos.json');

  Future<List?> cachedRepos() async {
    try {
      return jsonDecode(await (await _cache).readAsString())['repos'];
    } catch (_) {
      return null;
    }
  }

  /// Sends the saved ETag: GitHub answers 304 with no body if nothing changed.
  Future<List> repos() async {
    final file = await _cache;
    Map? old;
    try {
      old = jsonDecode(await file.readAsString());
    } catch (_) {}
    final r = await http.get(
        Uri.parse('https://api.github.com/user/repos?sort=updated&per_page=100'),
        headers: {..._headers, if (old?['etag'] != null) 'If-None-Match': old!['etag']});
    if (r.statusCode == 304) return old!['repos'];
    if (r.statusCode != 200) throw ApiError(r.statusCode, 'Could not load repos (${r.statusCode})');
    final list = jsonDecode(r.body) as List;
    await file.writeAsString(jsonEncode({'etag': r.headers['etag'], 'repos': list}));
    return list;
  }

  /// Copies the signing key, if there is one, into the repo's encrypted secrets.
  Future<void> uploadKey(String repo) async {
    final values = {
      'POCKETBUILD_KEYSTORE': await _store.read(key: 'ks'),
      'POCKETBUILD_KEY_PASSWORD': await _store.read(key: 'kspass'),
    };
    if (values.values.any((v) => v == null)) return;
    final pub = await _api('GET', '/repos/$repo/actions/secrets/public-key');
    final box = SealedBox(PublicKey(base64Decode(pub['key'])));
    for (final e in values.entries) {
      await _api('PUT', '/repos/$repo/actions/secrets/${e.key}', {
        'encrypted_value': base64Encode(box.encrypt(utf8.encode(e.value!))),
        'key_id': pub['key_id'],
      });
    }
  }

  Future<void> addWorkflow(String repo) async {
    final path = '/repos/$repo/contents/$_workflow';
    String? sha;
    try {
      final f = await _api('GET', path);
      final old = utf8.decode(base64Decode((f['content'] as String).replaceAll('\n', '')));
      if (old.contains('# pocketbuild:3')) return;
      sha = f['sha'];
    } on ApiError catch (e) {
      if (e.code != 404) rethrow;
    }
    await _api('PUT', path, {
      'message': 'Update PocketBuild workflow',
      'content': base64Encode(utf8.encode(_yaml)),
      if (sha != null) 'sha': sha,
    });
  }

  /// Starts a build and returns the request id used to find its run.
  Future<String> dispatch(String repo, String branch, String mode) async {
    final id = '${DateTime.now().millisecondsSinceEpoch}-$mode';
    final target = Abi.current() == Abi.androidX64
        ? 'android-x64'
        : Abi.current() == Abi.androidArm
            ? 'android-arm'
            : 'android-arm64';
    for (var i = 0;; i++) {
      try {
        await _api('POST', '/repos/$repo/actions/workflows/pocketbuild.yml/dispatches', {
          'ref': branch,
          'inputs': {'request_id': id, 'mode': mode, 'target': target},
        });
        return id;
      } on ApiError catch (e) {
        // A new workflow takes a few seconds to register.
        if (i >= 5 || (e.code != 404 && e.code != 422)) rethrow;
        await Future.delayed(Duration(seconds: 4));
      }
    }
  }

  Future<List> history(String repo) async {
    try {
      final d = await _api('GET',
          '/repos/$repo/actions/workflows/pocketbuild.yml/runs?event=workflow_dispatch&per_page=20');
      return d['workflow_runs'];
    } on ApiError catch (e) {
      if (e.code == 404) return [];
      rethrow;
    }
  }

  /// Follows GitHub's redirect by hand so the token is not sent to file storage.
  Future<http.StreamedResponse> _file(String url, http.Client client) async {
    final q = http.Request('GET', Uri.parse(url))
      ..headers.addAll(_headers)
      ..followRedirects = false;
    final first = await client.send(q);
    final location = first.headers['location'];
    if (location == null) throw ApiError(first.statusCode, 'Not available (${first.statusCode})');
    final r = await client.send(http.Request('GET', Uri.parse(location)));
    if (r.statusCode != 200) throw ApiError(r.statusCode, 'Download failed (${r.statusCode})');
    return r;
  }

  Future<List> jobs(String repo, int runId) async =>
      (await _api('GET', '/repos/$repo/actions/runs/$runId/jobs'))['jobs'];

  Future<String> log(String repo, int jobId) async {
    final client = http.Client();
    try {
      final r = await _file('https://api.github.com/repos/$repo/actions/jobs/$jobId/logs', client);
      return utf8.decode(await r.stream.toBytes(), allowMalformed: true);
    } finally {
      client.close();
    }
  }

  Future<File> apkFile(int runId) async =>
      File('${(await getTemporaryDirectory()).path}/build-$runId.apk');

  Future<void> downloadApk(
      String repo, int runId, http.Client client, void Function(double?) progress) async {
    final d = await _api('GET', '/repos/$repo/actions/runs/$runId/artifacts');
    final list = d['artifacts'] as List;
    if (list.isEmpty || list[0]['expired'] == true) {
      throw ApiError(0, 'This APK has expired on GitHub. Build again.');
    }
    final r = await _file(list[0]['archive_download_url'], client);
    final total = r.contentLength;
    final file = await apkFile(runId);
    final zip = File('${file.path}.zip');
    final sink = zip.openWrite();
    var got = 0;
    try {
      await for (final chunk in r.stream) {
        sink.add(chunk);
        got += chunk.length;
        progress(total == null || total == 0 ? null : got / total);
      }
      await sink.close();
      progress(null);
      final apk = ZipDecoder()
          .decodeBytes(await zip.readAsBytes())
          .files
          .firstWhere((f) => f.name.endsWith('.apk'));
      final part = File('${file.path}.part');
      await part.writeAsBytes(apk.content as List<int>);
      await part.rename(file.path);
      await File('${file.path}.txt').writeAsString(repo);
    } finally {
      await sink.close();
      if (await zip.exists()) await zip.delete();
    }
  }
}
