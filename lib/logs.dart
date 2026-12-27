import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'github.dart';
import 'main.dart';
import 'screens.dart';

class LogScreen extends StatefulWidget {
  const LogScreen(this.gh, this.repo, this.runId, {super.key});
  final GitHub gh;
  final String repo;
  final int runId;
  @override
  State<LogScreen> createState() => _LogState();
}

class _LogState extends State<LogScreen> {
  List steps = [];
  List<String> lines = [];
  String? note = 'Loading…';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final jobs = await widget.gh.jobs(widget.repo, widget.runId);
      if (jobs.isEmpty) {
        note = 'Waiting for a runner. Pull down to refresh.';
      } else {
        final job = jobs.first;
        steps = job['steps'] ?? [];
        if (job['status'] != 'completed') {
          note = 'The full log appears when the build finishes. Pull down to refresh.';
        } else {
          final text = await widget.gh.log(widget.repo, job['id']);
          final noise = RegExp(r'^\S+Z |\x1B\[[0-9;]*m', multiLine: true);
          final all = text.replaceAll(noise, '').split('\n');
          lines = all.length > 2000 ? all.sublist(all.length - 2000) : all;
          note = null;
        }
      }
    } catch (e) {
      note = '$e';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bad = RegExp(r'##\[error\]|error:|FAILURE|What went wrong|Exception');
    return Scaffold(
      appBar: AppBar(title: const Text('Build log'), actions: [
        IconButton(
            tooltip: 'Copy log',
            icon: const Icon(Icons.copy),
            onPressed: lines.isEmpty
                ? null
                : () => Clipboard.setData(ClipboardData(text: lines.join('\n')))),
      ]),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: 1 + lines.length,
          itemBuilder: (_, i) {
            if (i > 0) {
              final line = lines[i - 1];
              return Text(line,
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: bad.hasMatch(line) ? coral : muted));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final s in steps)
                Text(
                    '${s['conclusion'] == 'success' ? '✓' : s['conclusion'] == 'failure' ? '✗' : '•'}  ${s['name']}',
                    style: TextStyle(
                        height: 1.7,
                        color: s['conclusion'] == 'failure' ? coral : Colors.white)),
              const SizedBox(height: 12),
              if (note != null) Text(note!, style: soft),
            ]);
          },
        ),
      ),
    );
  }
}
