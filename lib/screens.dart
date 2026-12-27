import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'files.dart';
import 'github.dart';
import 'anim.dart';
import 'main.dart';
import 'shell.dart';

void open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
void go(BuildContext c, Widget w) =>
    Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => w));
const big = TextStyle(fontSize: 34, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.8);
TextStyle get soft => TextStyle(color: muted, height: 1.5);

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
          child: ListView(padding: EdgeInsets.all(28), children: [
            SizedBox(height: 56),
            Align(
                alignment: Alignment.centerLeft,
                child: Image.asset('assets/logo.png', width: 88)),
            SizedBox(height: 24),
            Text('Ship Flutter apps from your pocket', style: big),
            SizedBox(height: 12),
            Text('Pick a repo, tap build and install the APK. GitHub does the heavy lifting.',
                style: soft),
            SizedBox(height: 40),
            if (clientId.isEmpty)
              Text('Missing Client ID. Run with --dart-define=GITHUB_CLIENT_ID=your_id',
                  style: TextStyle(color: coral))
            else if (code == null)
              FilledButton(
                  onPressed: busy ? null : signIn,
                  child: Text(busy ? 'Contacting GitHub…' : 'Sign in with GitHub'))
            else ...[
              Text('Enter this code on GitHub', style: soft),
              SizedBox(height: 8),
              SelectableText(code!, style: big.copyWith(color: sky, letterSpacing: 4)),
              SizedBox(height: 16),
              FilledButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code!));
                    open('https://github.com/login/device');
                  },
                  child: Text('Copy code and open GitHub')),
              SizedBox(height: 16),
              LinearProgressIndicator(),
            ],
            if (error != null)
              Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(error!, style: TextStyle(color: coral))),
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
  List? repos;
  String? error;
  String query = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  /// Shows the saved list first, then asks GitHub whether it changed.
  Future<void> load() async {
    final saved = await widget.gh.cachedRepos();
    if (saved != null && mounted) setState(() => repos = saved);
    try {
      final fresh = await widget.gh.repos();
      error = null;
      repos = fresh;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() {});
  }

  void openRepo(Map r) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => FilesScreen(widget.gh, r)));

  @override
  Widget build(BuildContext context) {
    final list = (repos ?? [])
        .where((r) => '${r['full_name']}'.toLowerCase().contains(query))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('Projects', style: TextStyle(fontWeight: FontWeight.w900))),
      floatingActionButton: FloatingActionButton.extended(
        icon: Icon(Icons.add),
        label: Text('New project'),
        onPressed: () async {
          final r = await newProject(context, widget.gh);
          if (r == null || !mounted) return;
          load();
          openRepo(r);
        },
      ),
      body: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
              onChanged: (v) => setState(() => query = v.toLowerCase()),
              decoration: InputDecoration(hintText: 'Search repos', prefixIcon: Icon(Icons.search))),
        ),
        Expanded(
          child: repos == null && error == null
              ? Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                    if (error != null) Text('$error\nPull down to retry.', style: soft),
                    if (repos != null && list.isEmpty) Text('No repos found.', style: soft),
                    for (final (i, r) in list.indexed)
                      Appear(
                        index: i,
                        child: Brutal(
                        child: ListTile(
                          leading: Icon(r['private'] ? Icons.lock : Icons.folder, color: sky),
                          title: Text(r['name'], style: TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(
                              '${r['private'] ? 'Private' : 'Public'} · ${r['language'] ?? 'Other'} · ${'${r['updated_at']}'.split('T').first}',
                              style: soft),
                          onTap: () => openRepo(r),
                        ),
                      )),
                  ]),
                ),
        ),
      ]),
    );
  }
}
