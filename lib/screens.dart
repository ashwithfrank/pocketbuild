import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'files.dart';
import 'github.dart';
import 'main.dart';
import 'shell.dart';

void open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
void go(BuildContext c, Widget w) =>
    Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => w));
const big = TextStyle(fontSize: 34, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.8);
const soft = TextStyle(color: muted, height: 1.5);

class LoginScreen extends StatefulWidget {
  const LoginScreen(this.gh, {super.key});
  final GitHub gh;
  @override
  State<LoginScreen> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  String? code, error;
  bool busy = false;

  Future<void> signIn() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final d = await widget.gh.startLogin();
      if (!mounted) return;
      setState(() => code = d['user_code']);
      await widget.gh.finishLogin(d, () => mounted);
      if (mounted) go(context, Shell(widget.gh));
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          code = null;
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(28), children: [
            const SizedBox(height: 56),
            Align(
                alignment: Alignment.centerLeft,
                child: Image.asset('assets/logo.png', width: 88)),
            const SizedBox(height: 24),
            const Text('Ship Flutter apps from your pocket', style: big),
            const SizedBox(height: 12),
            const Text('Pick a repo, tap build and install the APK. GitHub does the heavy lifting.',
                style: soft),
            const SizedBox(height: 40),
            if (clientId.isEmpty)
              const Text('Missing Client ID. Run with --dart-define=GITHUB_CLIENT_ID=your_id',
                  style: TextStyle(color: coral))
            else if (code == null)
              FilledButton(
                  onPressed: busy ? null : signIn,
                  child: Text(busy ? 'Contacting GitHub…' : 'Sign in with GitHub'))
            else ...[
              const Text('Enter this code on GitHub', style: soft),
              const SizedBox(height: 8),
              SelectableText(code!, style: big.copyWith(color: sky, letterSpacing: 4)),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code!));
                    open('https://github.com/login/device');
                  },
                  child: const Text('Copy code and open GitHub')),
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if (error != null)
              Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(error!, style: const TextStyle(color: coral))),
          ]),
        ),
      );
}

class ReposScreen extends StatefulWidget {
  const ReposScreen(this.gh, {super.key});
  final GitHub gh;
  @override
  State<ReposScreen> createState() => _ReposState();
}

class _ReposState extends State<ReposScreen> {
  late Future<List> repos = widget.gh.repos();
  String query = '';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Projects')),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('New project'),
          onPressed: () async {
            final r = await newProject(context, widget.gh);
            if (r == null || !context.mounted) return;
            setState(() {
              repos = widget.gh.repos();
            });
            Navigator.push(
                context, MaterialPageRoute(builder: (_) => FilesScreen(widget.gh, r)));
          },
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
                onChanged: (v) => setState(() => query = v.toLowerCase()),
                decoration: const InputDecoration(
                    hintText: 'Search repos', prefixIcon: Icon(Icons.search))),
          ),
          Expanded(
            child: FutureBuilder<List>(
              future: repos,
              builder: (context, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = (s.data ?? [])
                    .where((r) => '${r['full_name']}'.toLowerCase().contains(query))
                    .toList();
                return RefreshIndicator(
                  onRefresh: () async {
                    setState(() {
                      repos = widget.gh.repos();
                    });
                    await repos;
                  },
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (s.hasError)
                      Text('${s.error}\nPull down to retry.', style: soft)
                    else if (list.isEmpty)
                      const Text('No repos found. Push a Flutter project to GitHub, then pull down.',
                          style: soft),
                    for (final r in list)
                      // Card gives each tile its own Material, so colour scrolls under the search bar.
                      Card(
                        color: panel,
                        margin: const EdgeInsets.only(bottom: 10),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: const Icon(Icons.folder_rounded, color: sky),
                          title: Text(r['name']),
                          subtitle: Text(
                              '${r['private'] ? 'Private' : 'Public'} · ${r['language'] ?? 'Other'} · ${'${r['updated_at']}'.split('T').first}',
                              style: soft),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => FilesScreen(widget.gh, r))),
                        ),
                      ),
                  ]),
                );
              },
            ),
          ),
        ]),
      );
}

