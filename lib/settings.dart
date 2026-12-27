import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'downloads.dart';
import 'github.dart';
import 'main.dart';
import 'screens.dart';

final fontSize = ValueNotifier<double>(13);
const _store = FlutterSecureStorage();
Future<void> loadFontSize() async =>
    fontSize.value = double.tryParse(await _store.read(key: 'font') ?? '') ?? 13;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.gh, {super.key});
  final GitHub gh;
  @override
  State<SettingsScreen> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsScreen> {
  late final Future<Map> user = widget.gh.user();

  Future<void> signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(title: const Text('Sign out?'), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
      ]),
    );
    if (yes != true) return;
    await widget.gh.signOut();
    if (mounted) go(context, LoginScreen(widget.gh));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FutureBuilder<Map>(
            future: user,
            builder: (_, s) => ListTile(
              leading: CircleAvatar(
                  foregroundImage:
                      s.hasData ? NetworkImage(s.data!['avatar_url']) : null,
                  child: const Icon(Icons.person)),
              title: Text(s.data?['login'] ?? 'GitHub account'),
              subtitle: const Text('Signed in with GitHub', style: soft),
            ),
          ),
          const Divider(),
          ValueListenableBuilder<double>(
            valueListenable: fontSize,
            builder: (_, v, __) => ListTile(
              title: Text('Editor font size: ${v.round()}'),
              subtitle: Slider(
                  value: v,
                  min: 10,
                  max: 20,
                  divisions: 10,
                  onChanged: (n) => fontSize.value = n,
                  onChangeEnd: (n) => _store.write(key: 'font', value: '$n')),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Delete downloaded APKs'),
            onTap: () async {
              for (final f in await savedApks()) {
                await f.delete();
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Downloads cleared')));
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About PocketBuild'),
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
          ListTile(
              leading: const Icon(Icons.logout, color: coral),
              title: const Text('Sign out'),
              onTap: signOut),
        ]),
      );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('About')),
        body: ListView(padding: const EdgeInsets.all(28), children: [
          Center(child: Image.asset('assets/logo.png', width: 120)),
          const Text('PocketBuild', textAlign: TextAlign.center, style: big),
          const Text('Version 1.3.0', textAlign: TextAlign.center, style: soft),
          const SizedBox(height: 24),
          const Text(
              'Edit and build Flutter apps from your phone. Builds run in your own GitHub Actions.\n\nPocketBuild has no server of its own. Your sign-in token is kept in secure storage on this device.',
              style: soft),
          const SizedBox(height: 24),
          OutlinedButton(
              onPressed: () => open('https://ashwithfrank.github.io'),
              child: const Text('Developer website')),
          TextButton(
              onPressed: () => showLicensePage(context: context, applicationName: 'PocketBuild'),
              child: const Text('Open source licences')),
        ]),
      );
}
