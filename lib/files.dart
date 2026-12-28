import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'build.dart';
import 'editor.dart';
import 'github.dart';
import 'main.dart';
import 'media.dart';
import 'screens.dart';

Future<String?> ask(BuildContext context, String title, [String value = '']) {
  final c = TextEditingController(text: value);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, autocorrect: false),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text('OK')),
      ],
    ),
  );
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<Map?> newProject(BuildContext context, GitHub gh) async {
  final form = await showModalBottomSheet<Map>(
      context: context, isScrollControlled: true, builder: (_) => const ProjectForm());
  if (form == null || !context.mounted) return null;
  final String name = form['name'], id = form['id'], label = form['label'], about = form['about'];
  toast(context, 'Creating a private repo…');
  try {
    final r = await gh.createRepo(name, form['private']);
    final files = {
      'pubspec.yaml':
          'name: $name\n${about.isEmpty ? '' : 'description: ${jsonEncode(about)}\n'}publish_to: none\nversion: 1.0.0+1\nenvironment:\n  sdk: ">=3.4.0 <4.0.0"\ndependencies:\n  flutter:\n    sdk: flutter\nflutter:\n  uses-material-design: true\n',
      'lib/main.dart':
          "import 'package:flutter/material.dart';\n\nvoid main() => runApp(MaterialApp(\n      home: Scaffold(body: Center(child: Text('Hello from $name'))),\n    ));\n",
      if (id.isNotEmpty || label.isNotEmpty)
        'pocketbuild.env': 'APP_ID=$id\nAPP_LABEL=$label\n',
      '.gitignore': '.dart_tool/\nbuild/\n',
    };
    await gh.commitTree(r['full_name'], r['default_branch'], 'Add Flutter starter', [
      for (final f in files.entries)
        {'path': f.key, 'mode': '100644', 'type': 'blob', 'content': f.value}
    ]);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, '$e');
    return null;
  }
}

class FilesScreen extends StatefulWidget {
  const FilesScreen(this.gh, this.repo, {super.key});
  final GitHub gh;
  final Map repo;
  @override
  State<FilesScreen> createState() => _FilesState();
}

class _FilesState extends State<FilesScreen> {
  List? files;
  String dir = '';
  String? error;
  bool busy = false;
  final drafts = <String, Map>{};

  String get repo => widget.repo['full_name'];
  String get branch => widget.repo['default_branch'];

  @override
  void initState() {
    super.initState();
    draftsChanged.addListener(loadDrafts);
    refresh();
    loadDrafts();
  }

  @override
  void dispose() {
    draftsChanged.removeListener(loadDrafts);
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final list = await widget.gh.tree(repo, branch);
      error = null;
      files = list;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> loadDrafts() async {
    final root = (await draftFile(repo, branch, 'x')).parent;
    final found = <String, Map>{};
    if (await root.exists()) {
      await for (final f in root.list(recursive: true)) {
        if (f is File && f.path.endsWith('.json')) {
          final path = f.path.substring(root.path.length + 1, f.path.length - 5);
          try {
            found[path] = jsonDecode(await f.readAsString());
          } catch (_) {}
        }
      }
    }
    if (mounted) {
      setState(() {
        drafts
          ..clear()
          ..addAll(found);
      });
    }
  }

  Future<bool> run(Future<void> Function() job, String done) async {
    setState(() => busy = true);
    var ok = false;
    try {
      await job();
      ok = true;
      await refresh();
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    if (mounted) setState(() => busy = false);
    return ok;
  }

  Future<void> removeDraft(String path) async {
    final f = await draftFile(repo, branch, path);
    if (await f.exists()) await f.delete();
  }

  Future<void> commitAll() async {
    final message = await ask(context, 'Commit ${drafts.length} file(s) to $branch', 'Update files');
    if (message == null || message.isEmpty) return;
    final changes = Map<String, Map>.of(drafts);
    await run(() async {
      final modes = {for (final f in files!) f['path']: f['mode']};
      await widget.gh.commitTree(repo, branch, message, [
        for (final d in changes.entries)
          {
            'path': d.key,
            'mode': modes[d.key] ?? '100644',
            'type': 'blob',
            'content': d.value['crlf'] == true
                ? (d.value['text'] as String).replaceAll('\n', '\r\n')
                : d.value['text'],
          }
      ], {
        for (final d in changes.entries) d.key: d.value['sha']
      });
      for (final p in changes.keys) {
        await removeDraft(p);
      }
      await loadDrafts();
    }, 'Pushed');
  }

  Future<void> create(bool folder) async {
    final name = await ask(context, folder ? 'New folder name' : 'New file name');
    if (name == null || name.isEmpty) return;
    final path = '${dir.isEmpty ? '' : '$dir/'}$name${folder ? '/.gitkeep' : ''}';
    if (files!.any((f) => f['path'] == path || '${f['path']}'.startsWith('$path/'))) {
      if (mounted) toast(context, 'That name already exists.');
      return;
    }
    await run(
        () => widget.gh.commitTree(repo, branch, 'Add $path',
            [{'path': path, 'mode': '100644', 'type': 'blob', 'content': ''}]),
        'Created');
  }

  /// Renames when [to] is given, otherwise deletes. Works for files and folders.
  Future<void> change(String path, [String? to]) async {
    if (drafts.keys.any((p) => p == path || p.startsWith('$path/'))) {
      toast(context, 'Commit or discard the drafts here first.');
      return;
    }
    final hit = files!.where((f) => f['path'] == path || '${f['path']}'.startsWith('$path/'));
    await run(
        () => widget.gh.commitTree(repo, branch, '${to == null ? 'Delete' : 'Rename'} $path', [
              for (final f in hit) ...[
                {'path': f['path'], 'mode': f['mode'], 'type': 'blob', 'sha': null},
                if (to != null)
                  {
                    'path': '$to${'${f['path']}'.substring(path.length)}',
                    'mode': f['mode'],
                    'type': 'blob',
                    'sha': f['sha']
                  },
              ]
            ]),
        to == null ? 'Deleted' : 'Renamed');
  }

  Future<void> options(String name) async {
    final path = '${dir.isEmpty ? '' : '$dir/'}$name';
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: Icon(Icons.edit),
              title: Text('Rename $name'),
              onTap: () => Navigator.pop(c, 'r')),
          ListTile(
              leading: Icon(Icons.delete, color: coral),
              title: Text('Delete $name'),
              onTap: () => Navigator.pop(c, 'd')),
        ]),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'r') {
      final n = await ask(context, 'Rename to', name);
      if (n == null || n.isEmpty || n == name || n.contains('/')) return;
      final to = '${dir.isEmpty ? '' : '$dir/'}$n';
      if (files!.any((f) => f['path'] == to || '${f['path']}'.startsWith('$to/'))) {
        if (mounted) toast(context, 'That name already exists.');
        return;
      }
      await change(path, to);
    } else {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Delete $name?'),
          content: Text('This is committed to GitHub right away.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Delete')),
          ],
        ),
      );
      if (yes == true) await change(path);
    }
  }

  Future<void> addSheet() async {
    final folder = await showModalBottomSheet<bool>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: Icon(Icons.note_add),
              title: Text('New file'),
              onTap: () => Navigator.pop(c, false)),
          ListTile(
              leading: Icon(Icons.create_new_folder),
              title: Text('New folder'),
              onTap: () => Navigator.pop(c, true)),
        ]),
      ),
    );
    if (folder != null && mounted) await create(folder);
  }

  Future<void> openFile(String path) async {
    final page = isMedia(path)
        ? MediaScreen(widget.gh, repo, branch, path)
        : EditorScreen(widget.gh, repo, branch, path) as Widget;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    // Picks up commits and discarded drafts from the editor.
    await loadDrafts();
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final prefix = dir.isEmpty ? '' : '$dir/';
    final folders = <String>{}, names = <String>[];
    for (final e in files ?? []) {
      final String p = e['path'];
      if (!p.startsWith(prefix)) continue;
      final rest = p.substring(prefix.length).split('/');
      rest.length > 1 ? folders.add(rest.first) : names.add(rest.first);
    }
    void up() => setState(
        () => dir = dir.contains('/') ? dir.substring(0, dir.lastIndexOf('/')) : '');
    return PopScope(
      canPop: dir.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) up();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(dir.isEmpty ? widget.repo['name'] : dir.split('/').last,
              style: TextStyle(fontSize: 18)),
          actions: [
            IconButton(
                tooltip: 'Build',
                icon: Icon(Icons.rocket_launch),
                onPressed: () {
                  if (drafts.isNotEmpty) toast(context, 'Uncommitted drafts are not in the build.');
                  Navigator.push(context,
                      MaterialPageRoute(builder: (_) => BuildScreen(widget.gh, widget.repo)));
                }),
            IconButton(
                tooltip: 'Commit',
                icon: Badge(
                    isLabelVisible: drafts.isNotEmpty,
                    label: Text('${drafts.length}'),
                    child: Icon(Icons.cloud_upload)),
                onPressed: drafts.isEmpty || busy || files == null ? null : commitAll),
          ],
        ),
        floatingActionButton: files == null || busy
            ? null
            : FloatingActionButton(onPressed: addSheet, child: Icon(Icons.add)),
        body: Column(children: [
          if (busy) LinearProgressIndicator(),
          Expanded(
            child: files == null
                ? Center(
                    child: error == null
                        ? CircularProgressIndicator()
                        : Text(error!, style: soft))
                : RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView(padding: EdgeInsets.only(bottom: 96), children: [
                      for (final d in folders)
                        ListTile(
                          leading: Icon(Icons.folder, color: sky),
                          title: Text(d),
                          onTap: () => setState(() => dir = '$prefix$d'),
                          onLongPress: busy ? null : () => options(d),
                        ),
                      for (final n in names)
                        ListTile(
                          leading: Icon(
                              isMedia(n) ? Icons.perm_media_outlined : Icons.description_outlined,
                              color: n.endsWith('.dart') ? amber : muted),
                          title: Text(n),
                          trailing: drafts.containsKey('$prefix$n')
                              ? Icon(Icons.circle, size: 10, color: amber)
                              : null,
                          onTap: () => openFile('$prefix$n'),
                          onLongPress: busy ? null : () => options(n),
                        ),
                    ]),
                  ),
          ),
        ]),
      ),
    );
  }
}

class ProjectForm extends StatefulWidget {
  const ProjectForm({super.key});
  @override
  State<ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<ProjectForm> {
  final name = TextEditingController(), label = TextEditingController();
  final id = TextEditingController(), about = TextEditingController();
  bool private = true;
  String? error;

  Widget field(TextEditingController c, String hint) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
            controller: c, autocorrect: false, decoration: InputDecoration(labelText: hint)),
      );

  void submit() {
    final n = name.text.trim(), i = id.text.trim(), l = label.text.trim();
    String? bad;
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(n)) {
      bad = 'Project name: lowercase letters, numbers and _.';
    } else if (i.isNotEmpty && !RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$').hasMatch(i)) {
      bad = 'Package name should look like com.name.app';
    } else if (!RegExp(r'^[A-Za-z0-9 _-]*$').hasMatch(l)) {
      bad = 'App name: letters, numbers, spaces, - and _.';
    }
    if (bad != null) return setState(() => error = bad);
    Navigator.pop(context,
        {'name': n, 'id': i, 'label': l, 'about': about.text.trim(), 'private': private});
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field(name, 'Project name'),
            field(label, 'App name (optional)'),
            field(id, 'Package name (optional)'),
            field(about, 'Description (optional)'),
            SwitchListTile(
                title: const Text('Private repo'),
                value: private,
                onChanged: (v) => setState(() => private = v)),
            if (error != null) Text(error!, style: TextStyle(color: coral)),
            const SizedBox(height: 8),
            FilledButton(onPressed: submit, child: const Text('Create project')),
          ]),
        ),
      );
}
