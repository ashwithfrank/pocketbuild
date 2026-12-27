import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'editor.dart';
import 'github.dart';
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
  static const steps = ['Prepare workflow', 'Start build', 'Wait for a runner', 'Build APK'];
  int step = -1; // 4 means finished
  bool failed = false, loading = true;
  String? error;
  List runs = [];
  final saved = <int>{};
  int? downloading;
  double? progress;
  http.Client? client;

  String get name => widget.repo['full_name'];
  bool get running => step >= 0 && step < 4 && !failed;
  void update(VoidCallback f) {
    if (mounted) setState(f);
  }

  @override
  void initState() {
    super.initState();
    loadHistory();
  }

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  Future<void> refresh() async {
    final list = await widget.gh.history(name);
    for (final r in list) {
      if (await (await widget.gh.apkFile(r['id'])).exists()) saved.add(r['id']);
    }
    update(() => runs = list);
  }

  Future<void> loadHistory() async {
    try {
      await refresh();
      // Resume tracking a build that is still running.
      if (mounted && runs.isNotEmpty && runs.first['status'] != 'completed') {
        final id = runs.first['id'];
        update(() => step = 2);
        watch((r) => r['id'] == id);
      }
    } catch (e) {
      update(() => error = '$e');
    }
    update(() => loading = false);
  }

  void fail(Object e) => update(() {
        failed = true;
        error = '$e';
      });

  Future<void> start() async {
    update(() {
      step = 0;
      failed = false;
      error = null;
    });
    try {
      await widget.gh.addWorkflow(name);
      update(() => step = 1);
      final id = await widget.gh.dispatch(name, widget.repo['default_branch']);
      update(() => step = 2);
      await watch((r) => r['display_title'] == 'PocketBuild $id');
    } catch (e) {
      fail(e);
    }
  }

  Future<void> watch(bool Function(dynamic) match) async {
    var misses = 0, errors = 0;
    try {
      while (mounted) {
        await Future.delayed(const Duration(seconds: 6));
        if (!mounted) return;
        try {
          await refresh();
          errors = 0;
        } catch (e) {
          if (e is ApiError || ++errors > 5) rethrow;
          continue;
        }
        final found = runs.where(match);
        if (found.isEmpty) {
          if (++misses > 20) throw ApiError(0, 'Build not found. Check GitHub Actions.');
          continue;
        }
        final r = found.first;
        if (r['status'] == 'in_progress') update(() => step = 3);
        if (r['status'] == 'completed') {
          if (r['conclusion'] != 'success') {
            throw ApiError(0, 'Build ${r['conclusion']}. Tap it below to read the log.');
          }
          update(() => step = 4);
          return;
        }
      }
    } catch (e) {
      fail(e);
    }
  }

  Future<void> install(int id) async {
    update(() => error = null);
    try {
      final file = await widget.gh.apkFile(id);
      if (!await file.exists()) {
        update(() {
          downloading = id;
          progress = 0;
        });
        client = http.Client();
        var shown = -1;
        await widget.gh.downloadApk(name, id, client!, (v) {
          final pct = v == null ? -2 : (v * 100).floor();
          if (pct != shown) update(() => progress = v);
          shown = pct;
        });
        saved.add(id);
      }
      if (!mounted) return;
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) update(() => error = result.message);
    } catch (e) {
      update(() => error = '$e');
    } finally {
      client?.close();
      update(() => downloading = null);
    }
  }

  Future<void> confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: panel,
        title: Text(downloading != null ? 'Cancel download?' : 'Leave this build?'),
        content: Text(downloading != null
            ? 'Leaving stops the download.'
            : step < 2
                ? 'The build may not have started yet. Leaving could stop it.'
                : 'It keeps running on GitHub. Open this repo again to follow it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  Widget stepRow(int i) {
    final done = step > i, now = step == i;
    final color = done ? mint : now ? (failed ? coral : amber) : muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        SizedBox(
          width: 24,
          height: 24,
          child: now && !failed
              ? const CircularProgressIndicator(strokeWidth: 3, color: amber)
              : Icon(done ? Icons.check_circle : now ? Icons.cancel : Icons.circle_outlined,
                  color: color),
        ),
        const SizedBox(width: 16),
        Text(steps[i], style: TextStyle(color: done || now ? Colors.white : muted)),
      ]),
    );
  }

  Widget runTile(Map r) {
    final int id = r['id'];
    final ok = r['conclusion'] == 'success';
    final done = r['status'] == 'completed';
    final when = DateTime.parse(r['created_at']).toLocal().toString().substring(0, 16);
    final busy = downloading == id;
    return Card(
      color: panel,
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(children: [
        ListTile(
          leading: Icon(!done ? Icons.schedule : ok ? Icons.check_circle : Icons.cancel,
              color: !done ? amber : ok ? mint : coral),
          title: Text('Build #${r['run_number']}'),
          subtitle: Text('$when\nTap for log', style: soft),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => LogScreen(widget.gh, name, id))),
          trailing: ok
              ? IconButton.filledTonal(
                  tooltip: saved.contains(id) ? 'Install' : 'Download',
                  onPressed: downloading == null ? () => install(id) : null,
                  icon: Icon(saved.contains(id) ? Icons.install_mobile : Icons.download))
              : null,
        ),
        if (busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(children: [
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 6),
              Text(progress == null ? 'Preparing APK…' : 'Downloading ${(progress! * 100).floor()}%',
                  style: soft),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !running && downloading == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) confirmLeave();
        },
        child: Scaffold(
          appBar: AppBar(),
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
            Text(widget.repo['name'], style: big),
            Text('Debug APK from ${widget.repo['default_branch']}', style: soft),
            const SizedBox(height: 16),
            OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => FilesScreen(
                            widget.gh, name, widget.repo['default_branch']))),
                icon: const Icon(Icons.code),
                label: const Text('Edit code')),
            const SizedBox(height: 16),
            if (step >= 0)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(20)),
                child: Column(children: [for (var i = 0; i < steps.length; i++) stepRow(i)]),
              ),
            if (error != null)
              Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(error!, style: const TextStyle(color: coral))),
            FilledButton.icon(
                onPressed: running || loading ? null : start,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(running ? 'Building…' : 'Build APK')),
            const SizedBox(height: 24),
            const Text('History', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (loading)
              const Center(child: CircularProgressIndicator())
            else if (runs.isEmpty)
              const Text('No builds yet. Tap Build APK to make the first one.', style: soft),
            for (final r in runs) runTile(r),
          ]),
        ),
      );
}
