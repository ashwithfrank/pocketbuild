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
      builder: (c) => AlertDialog(title: Text('Sign out?'), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Sign out')),
      ]),
    );
    if (yes != true) return;
    await widget.gh.signOut();
    if (mounted) go(context, LoginScreen(widget.gh));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Settings')),
        body: ListView(padding: EdgeInsets.all(16), children: [
          FutureBuilder<Map>(
            future: user,
            builder: (_, s) => ListTile(
              leading: CircleAvatar(
                  foregroundImage:
                      s.hasData ? NetworkImage(s.data!['avatar_url']) : null,
                  child: Icon(Icons.person)),
              title: Text(s.data?['login'] ?? 'GitHub account'),
              subtitle: Text('Signed in with GitHub', style: soft),
            ),
          ),
          Divider(),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {themeMode.value},
              onSelectionChanged: (s) => setTheme(s.first),
            ),
          ),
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
            leading: Icon(Icons.cleaning_services_outlined),
            title: Text('Delete downloaded APKs'),
            onTap: () async {
              for (final f in await savedApks()) {
                await f.delete();
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('Downloads cleared')));
              }
            },
          ),
          ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('About PocketBuild'),
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => AboutScreen())),
          ),
          ListTile(
              leading: Icon(Icons.logout, color: coral),
              title: Text('Sign out'),
              onTap: signOut),
        ]),
      );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('About')),
        body: ListView(padding: EdgeInsets.all(28), children: [
          Center(child: Image.asset('assets/logo.png', width: 120)),
          Text('PocketBuild', textAlign: TextAlign.center, style: big),
          Text('Version 1.4.0', textAlign: TextAlign.center, style: soft),
          SizedBox(height: 24),
          Text(
              'Edit and build Flutter apps from your phone. Builds run in your own GitHub Actions.\n\nPocketBuild has no server of its own. Your sign-in token is kept in secure storage on this device.',
              style: soft),
          SizedBox(height: 24),
          OutlinedButton(
              onPressed: () => open('https://ashwithfrank.github.io'),
              child: Text('Developer website')),
          TextButton(
              onPressed: () => showLicensePage(context: context, applicationName: 'PocketBuild'),
              child: Text('Open source licences')),
        ]),
      );
}
