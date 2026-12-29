import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'build.dart';
import 'github.dart';
import 'main.dart';

const buildSteps = ['Prepare workflow', 'Start build', 'Wait for a runner', 'Build APK'];
final navKey = GlobalKey<NavigatorState>();

class Job {
  Job(this.repo);
  final Map repo;
  int step = -1; // 4 means finished
  bool failed = false;
  String? error;
  int? downloading, ready;
  double? progress;
  http.Client? client;
  bool get running => step >= 0 && step < 4 && !failed;
  String get name => repo['full_name'];
}

/// Builds and downloads live here, so they continue when a screen is closed.
class Jobs extends ChangeNotifier {
  final all = <String, Job>{};
  String? visible; // repo whose build screen is open

  Job of(Map repo) => all.putIfAbsent(repo['full_name'], () => Job(repo));
  void show(String? name) {
    visible = name;
    Future.microtask(notifyListeners);
  }

  void dismiss(String name) {
    all.remove(name)?.client?.close();
    notifyListeners();
  }

  void clear() {
    for (final name in all.keys.toList()) {
      dismiss(name);
    }
  }

  Future<void> build(GitHub gh, Job j, String mode) async {
    j
      ..step = 0
      ..failed = false
      ..error = null
      ..ready = null;
    notifyListeners();
    try {
      await gh.addWorkflow(j.name);
      if (mode == 'release') await gh.uploadKey(j.name);
      j.step = 1;
      notifyListeners();
      final id = await gh.dispatch(j.name, j.repo['default_branch'], mode);
      j.step = 2;
      notifyListeners();
      await follow(gh, j, (r) => r['display_title'] == 'PocketBuild $id');
    } catch (e) {
      j
        ..failed = true
        ..error = '$e';
      notifyListeners();
    }
  }

  Future<void> follow(GitHub gh, Job j, bool Function(dynamic) match) async {
    var misses = 0, errors = 0;
    while (all[j.name] == j) {
      await Future.delayed(const Duration(seconds: 6));
      List found;
      try {
        found = (await gh.history(j.name)).where(match).toList();
        errors = 0;
      } catch (e) {
        if (e is ApiError || ++errors > 10) rethrow;
        continue;
      }
      if (found.isEmpty) {
        if (++misses > 20) throw ApiError(0, 'Build not found. Check GitHub Actions.');
        continue;
      }
      final r = found.first;
      if (r['status'] == 'in_progress' && j.step != 3) {
        j.step = 3;
        notifyListeners();
      }
      if (r['status'] == 'completed') {
        if (r['conclusion'] != 'success') {
          throw ApiError(0, 'Build ${r['conclusion']}. Open its log in History.');
        }
        j
          ..step = 4
          ..ready = r['id'];
        notifyListeners();
        return;
      }
    }
  }

  /// Returns true when the APK is on the device.
  Future<bool> download(GitHub gh, Job j, int id) async {
    if (await (await gh.apkFile(id)).exists()) return true;
    if (j.downloading != null) return false;
    j
      ..downloading = id
      ..progress = 0
      ..error = null;
    notifyListeners();
    var shown = -1;
    try {
      j.client = http.Client();
      await gh.downloadApk(j.name, id, j.client!, (v) {
        final pct = v == null ? -2 : (v * 100).floor();
        j.progress = v;
        if (pct != shown) notifyListeners();
        shown = pct;
      });
      j.ready = id;
      return true;
    } catch (e) {
      j.error = '$e';
      return false;
    } finally {
      j.client?.close();
      j.downloading = null;
      notifyListeners();
    }
  }
}

final jobs = Jobs();

class JobCard extends StatelessWidget {
  const JobCard(this.gh, {super.key});
  final GitHub gh;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: jobs,
        builder: (context, _) {
          final active = jobs.all.values.where((j) =>
              j.name != jobs.visible && (j.step >= 0 || j.downloading != null || j.ready != null));
          final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
          if (active.isEmpty || keyboard) return const SizedBox.shrink();
          final j = active.last;
          final status = j.downloading != null
              ? 'Downloading ${((j.progress ?? 1) * 100).floor()}%'
              : j.failed
                  ? 'Build failed'
                  : j.running
                      ? '${buildSteps[j.step]}…'
                      : 'APK ready. Tap to install.';
          return Positioned(
            left: 12,
            right: 92,
            bottom: 96 + MediaQuery.paddingOf(context).bottom,
            child: Brutal(
              margin: EdgeInsets.zero,
              child: ListTile(
                dense: true,
                title: Text(j.repo['name'], style: const TextStyle(fontWeight: FontWeight.w900)),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(status),
                  if (j.running || j.downloading != null)
                    LinearProgressIndicator(value: j.downloading != null ? j.progress : null),
                ]),
                trailing: j.running || j.downloading != null
                    ? null
                    : IconButton(
                        onPressed: () => jobs.dismiss(j.name), icon: const Icon(Icons.close)),
                onTap: () => navKey.currentState?.push(
                    MaterialPageRoute(builder: (_) => BuildScreen(gh, j.repo))),
              ),
            ),
          );
        },
      );
}
