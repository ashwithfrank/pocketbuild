import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'main.dart';
import 'screens.dart';

const appVersion = '1.5.0';
const updateRepo =
    String.fromEnvironment('UPDATE_REPO', defaultValue: 'ashwithfrank/pocketbuild');

bool _newer(String a, String b) {
  List<int> parts(String v) => RegExp(r'\d+').allMatches(v).map((m) => int.parse(m[0]!)).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final l = i < x.length ? x[i] : 0, r = i < y.length ? y[i] : 0;
    if (l != r) return l > r;
  }
  return false;
}

/// [manual] also reports "up to date" and errors. The automatic check stays quiet.
Future<void> checkUpdate(BuildContext context, {bool manual = false}) async {
  void say(String m) {
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  try {
    final r = await http.get(
        Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 10));
    if (r.statusCode == 404) return say('No published release found.');
    if (r.statusCode != 200) return say('Could not check (${r.statusCode}).');
    final d = jsonDecode(r.body);
    final String tag = d['tag_name'];
    if (!_newer(tag, appVersion)) return say('You have the latest version.');
    if (!context.mounted) return;
    final apk = (d['assets'] as List).where((a) => '${a['name']}'.endsWith('.apk'));
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.system_update, size: 48, color: sky),
            const SizedBox(height: 12),
            Text('$tag is available', style: big.copyWith(fontSize: 24)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(child: Text(d['body'] ?? '', style: soft)),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                open(apk.isEmpty ? d['html_url'] : apk.first['browser_download_url']);
                Navigator.pop(c);
              },
              child: Text(apk.isEmpty ? 'View release' : 'Download update'),
            ),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Later')),
          ]),
        ),
      ),
    );
  } catch (_) {
    say('Could not check. Are you online?');
  }
}
