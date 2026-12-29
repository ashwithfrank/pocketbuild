import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'github.dart';
import 'jobs.dart';
import 'logs.dart';
import 'main.dart';
import 'screens.dart';

class BuildScreen extends StatefulWidget {
  const BuildScreen(this.gh, this.repo, {super.key});
  final GitHub gh;
  final Map repo;
  @override
  State<BuildScreen> createState() => _BuildState();
}

class _BuildState extends State<BuildScreen> {
  late final Job job = jobs.of(widget.repo);
  List runs = [];
  final saved = <int>{};
  bool loading = true;
  int last = -1;
  String? error;

  @override
  void initState() {
    super.initState();
    jobs.show(job.name);
    jobs.addListener(changed);
    loadHistory();
  }

  @override
  void dispose() {
    jobs.removeListener(changed);
    jobs.show(null);
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    // Reload history when the build moves to a new step.
    if (job.step != last && (job.step >= 2 || job.failed)) {
      last = job.step;
      loadHistory();
    }
  }

  Future<void> loadHistory() async {
    try {
      final list = await widget.gh.history(job.name);
      for (final r in list) {
        if (await (await widget.gh.apkFile(r['id'])).exists()) saved.add(r['id']);
      }
      runs = list;
      // Pick up a build started earlier, for example before the app was restarted.
      if (mounted && job.step < 0 && list.isNotEmpty && list.first['status'] != 'completed') {
        final id = list.first['id'];
        job.step = 2;
        jobs.follow(widget.gh, job, (r) => r['id'] == id).catchError((Object e) {
          job.failed = true;
          job.error = '$e';
          jobs.show(jobs.visible);
        });
      }
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> start() async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.rocket_launch),
              title: const Text('Release'),
              subtitle: const Text('Smaller. Signed with your key if you made one.'),
              onTap: () => Navigator.pop(c, 'release')),
          ListTile(
              leading: const Icon(Icons.bug_report),
              title: const Text('Debug'),
              subtitle: const Text('Larger, for troubleshooting'),
              onTap: () => Navigator.pop(c, 'debug')),
        ]),
      ),
    );
    if (mode != null) jobs.build(widget.gh, job, mode);
  }

  Future<void> install(int id) async {
    if (!await jobs.download(widget.gh, job, id)) return;
    saved.add(id);
    if (!mounted) return; // the bottom card offers the install instead
    final result = await OpenFilex.open((await widget.gh.apkFile(id)).path);
    if (mounted) setState(() => error = result.type == ResultType.done ? null : result.message);
  }

  Widget stepRow(int i) {
    final done = job.step > i, now = job.step == i;
    final color = done ? mint : now ? (job.failed ? coral : amber) : muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        SizedBox(
          width: 24,
          height: 24,
          child: now && !job.failed
              ? CircularProgressIndicator(strokeWidth: 3, color: amber)
              : Icon(done ? Icons.check_circle : now ? Icons.cancel : Icons.circle_outlined,
                  color: color),
        ),
        const SizedBox(width: 16),
        Text(buildSteps[i], style: TextStyle(color: done || now ? fg : muted)),
      ]),
    );
  }

  Widget runTile(Map r) {
    final int id = r['id'];
    final ok = r['conclusion'] == 'success';
    final done = r['status'] == 'completed';
    final when = DateTime.parse(r['created_at']).toLocal().toString().substring(0, 16);
    final mode = '${r['display_title']}'.endsWith('-release') ? 'Release' : 'Debug';
    return Brutal(
      child: Column(children: [
        ListTile(
          leading: Icon(!done ? Icons.schedule : ok ? Icons.check_circle : Icons.cancel,
              color: !done ? amber : ok ? mint : coral),
          title: Text('Build #${r['run_number']} · $mode'),
          subtitle: Text('$when\nTap for log', style: soft),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => LogScreen(widget.gh, job.name, id))),
          trailing: ok
              ? IconButton.filledTonal(
                  onPressed: job.downloading == null ? () => install(id) : null,
                  icon: Icon(saved.contains(id) ? Icons.install_mobile : Icons.download))
              : null,
        ),
        if (job.downloading == id)
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: LinearProgressIndicator(value: job.progress)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.repo['name'])),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
          if (job.step >= 0)
            Brutal(
              tappable: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [for (var i = 0; i < buildSteps.length; i++) stepRow(i)]),
              ),
            ),
          for (final e in [error, job.error])
            if (e != null)
              Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(e, style: TextStyle(color: coral))),
          FilledButton.icon(
              onPressed: job.running || loading ? null : start,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(job.running ? 'Building…' : 'Build APK')),
          const SizedBox(height: 24),
          const Text('History', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (runs.isEmpty)
            Text('No builds yet.', style: soft),
          for (final r in runs) runTile(r),
        ]),
      );
}
