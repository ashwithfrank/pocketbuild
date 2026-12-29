import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'anim.dart';
import 'downloads.dart';
import 'github.dart';
import 'jobs.dart';
import 'keys.dart';
import 'main.dart';
import 'screens.dart';
import 'update.dart';

final fontSize = ValueNotifier<double>(13);
const _store = FlutterSecureStorage();
Future<void> loadFontSize() async =>
    fontSize.value = double.tryParse(await _store.read(key: 'font') ?? '') ?? 13;

Widget _badge(IconData icon, Color color) => Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
          color: color,
          border: Border.all(color: black, width: 2),
          borderRadius: BorderRadius.circular(6)),
      child: Icon(icon, size: 20, color: black),
    );

Widget _row(IconData icon, Color color, String title, String value, VoidCallback onTap) =>
    ListTile(
      leading: _badge(icon, color),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(value, style: soft),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );

Widget _section(int i, String title, List<Widget> children) => Appear(
      index: i,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2)),
        ),
        Brutal(tappable: false, child: Column(children: children)),
      ]),
    );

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
    jobs.clear();
    await widget.gh.signOut();
    if (mounted) go(context, LoginScreen(widget.gh));
  }

  Future<void> clearApks() async {
    for (final f in await savedApks()) {
      await f.delete();
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Downloads cleared')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Appear(
            child: Brutal(
              tappable: false,
              child: FutureBuilder<Map>(
                future: user,
                builder: (_, s) => ListTile(
                  contentPadding: const EdgeInsets.all(14),
                  leading: CircleAvatar(
                      radius: 28,
                      backgroundColor: pop,
                      foregroundImage: s.hasData ? NetworkImage(s.data!['avatar_url']) : null,
                      child: const Icon(Icons.person, color: black)),
                  title: Text(s.data?['name'] ?? s.data?['login'] ?? 'GitHub account',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  subtitle: Text(s.hasData ? '@${s.data!['login']}' : 'Signed in', style: soft),
                ),
              ),
            ),
          ),
          _section(1, 'APPEARANCE', [
            Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {themeMode.value},
                  onSelectionChanged: (s) => setTheme(s.first),
                ),
              ),
            ),
          ]),
          _section(2, 'EDITOR', [
            ValueListenableBuilder<double>(
              valueListenable: fontSize,
              builder: (_, v, __) => ListTile(
                leading: _badge(Icons.format_size, const Color(0xFF7CC7FF)),
                title: Text('Font size: ${v.round()}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Slider(
                    value: v,
                    min: 10,
                    max: 20,
                    divisions: 10,
                    onChanged: (n) => fontSize.value = n,
                    onChangeEnd: (n) => _store.write(key: 'font', value: '$n')),
              ),
            ),
          ]),
          _section(3, 'SIGNING', [
            _row(Icons.key, pop, 'Signing key', 'Create, back up or restore', () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const KeyScreen()))),
          ]),
          _section(3, 'STORAGE', [
            _row(Icons.cleaning_services, const Color(0xFF6BF0A6), 'Delete downloaded APKs',
                'Free up space', clearApks),
          ]),
          _section(4, 'APP', [
            _row(Icons.system_update, pop, 'Check for updates', 'Version $appVersion',
                () => checkUpdate(context, manual: true)),
            _row(Icons.info, const Color(0xFFFF9BD2), 'About PocketBuild', 'Licences and privacy',
                () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => const AboutScreen()))),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52), foregroundColor: coral),
                onPressed: signOut,
                icon: const Icon(Icons.logout),
                label: const Text('Sign out')),
          ),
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
          Text('Version $appVersion', textAlign: TextAlign.center, style: soft),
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
