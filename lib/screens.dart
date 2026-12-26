import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'github.dart';
import 'main.dart';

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
      if (mounted) go(context, ReposScreen(widget.gh));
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
            const Align(
                alignment: Alignment.centerLeft,
                child: Icon(Icons.rocket_launch_rounded, size: 56, color: amber)),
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

  Future<void> signOut() async {
    await widget.gh.signOut();
    if (mounted) go(context, LoginScreen(widget.gh));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your repos'), actions: [
          IconButton(onPressed: signOut, icon: const Icon(Icons.logout), tooltip: 'Sign out'),
        ]),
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
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          tileColor: panel,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          leading: const Icon(Icons.folder_rounded, color: sky),
                          title: Text(r['name']),
                          subtitle: Text(r['private'] ? 'Private' : 'Public', style: soft),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => BuildScreen(widget.gh, r))),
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

class BuildScreen extends StatefulWidget {
  const BuildScreen(this.gh, this.repo, {super.key});
  final GitHub gh;
  final Map repo;
  @override
  State<BuildScreen> createState() => _BuildState();
}

class _BuildState extends State<BuildScreen> {
  static const steps = ['Add build workflow', 'Start build', 'Wait for a runner', 'Build APK'];
  int step = -1; // 4 means finished
  bool failed = false, working = false;
  String? error, apk, url;
  Map? run;

  String get name => widget.repo['full_name'];
  void update(VoidCallback f) {
    if (mounted) setState(f);
  }

  Future<void> start() async {
    update(() {
      step = 0;
      failed = false;
      error = apk = url = null;
      run = null;
    });
    try {
      await widget.gh.addWorkflow(name);
      update(() => step = 1);
      final id = await widget.gh.dispatch(name, widget.repo['default_branch']);
      update(() => step = 2);
      var misses = 0, errors = 0;
      while (mounted) {
        await Future.delayed(const Duration(seconds: 6));
        try {
          final r = await widget.gh.findRun(name, id);
          errors = 0;
          if (r == null) {
            if (++misses > 20) throw ApiError(0, 'Build not found. Check the Actions tab on GitHub.');
            continue;
          }
          run = r;
          update(() {
            url = r['html_url'];
            if (r['status'] == 'in_progress') step = 3;
          });
          if (r['status'] == 'completed') break;
        } catch (e) {
          if (e is ApiError || ++errors > 5) rethrow;
        }
      }
      if (!mounted) return;
      if (run!['conclusion'] != 'success') {
        throw ApiError(0, 'Build ${run!['conclusion']}. Open the log to see why.');
      }
      update(() => step = 4);
    } catch (e) {
      update(() {
        failed = true;
        error = '$e';
      });
    }
  }

  Future<void> install() async {
    update(() {
      working = true;
      error = null;
    });
    try {
      apk ??= await widget.gh.downloadApk(name, run!['id']);
      final result = await OpenFilex.open(apk!);
      if (result.type != ResultType.done) update(() => error = result.message);
    } catch (e) {
      update(() => error = '$e');
    }
    update(() => working = false);
  }

  Widget stepRow(int i) {
    final done = step > i, now = step == i;
    final color = done ? mint : now ? (failed ? coral : amber) : muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        SizedBox(
          width: 26,
          height: 26,
          child: now && !failed
              ? const CircularProgressIndicator(strokeWidth: 3, color: amber)
              : Icon(done ? Icons.check_circle : now ? Icons.cancel : Icons.circle_outlined,
                  color: color),
        ),
        const SizedBox(width: 16),
        Text(steps[i], style: TextStyle(fontSize: 16, color: done || now ? Colors.white : muted)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = step >= 0 && step < 4 && !failed;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 32), children: [
        Text(widget.repo['name'], style: big),
        Text('Debug APK from ${widget.repo['default_branch']}', style: soft),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(20)),
          child: Column(children: [for (var i = 0; i < steps.length; i++) stepRow(i)]),
        ),
        const SizedBox(height: 20),
        if (error != null)
          Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(error!, style: const TextStyle(color: coral))),
        if (step == 4)
          FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: mint, foregroundColor: ink),
              onPressed: working ? null : install,
              icon: const Icon(Icons.download),
              label: Text(working ? 'Downloading…' : 'Download and install'))
        else
          FilledButton.icon(
              onPressed: running ? null : start,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(running ? 'Building…' : 'Build APK')),
        if (url != null)
          TextButton(onPressed: () => open(url!), child: const Text('Open build log')),
        if (running)
          const Text('Stay on this screen until the build finishes.',
              textAlign: TextAlign.center, style: soft),
      ]),
    );
  }
}
