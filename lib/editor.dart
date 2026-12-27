import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'github.dart';
import 'main.dart';
import 'screens.dart';
import 'settings.dart';

Future<File> draftFile(String repo, String branch, String path) async => File(
    '${(await getApplicationSupportDirectory()).path}/drafts/$repo/${Uri.encodeComponent(branch)}/$path.json');

class FilesScreen extends StatefulWidget {
  const FilesScreen(this.gh, this.repo, this.branch, {this.dir = '', this.all, super.key});
  final GitHub gh;
  final String repo, branch, dir;
  final List? all;
  @override
  State<FilesScreen> createState() => _FilesState();
}

class _FilesState extends State<FilesScreen> {
  late final Future<List> files = widget.all != null
      ? Future.value(widget.all)
      : widget.gh.tree(widget.repo, widget.branch);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.dir.isEmpty ? 'Files' : widget.dir)),
        body: FutureBuilder<List>(
          future: files,
          builder: (_, s) {
            if (s.hasError) return Center(child: Text('${s.error}', style: soft));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final prefix = widget.dir.isEmpty ? '' : '${widget.dir}/';
            final folders = <String>{}, names = <String>[];
            for (final e in s.data!) {
              final String p = e['path'];
              if (!p.startsWith(prefix)) continue;
              final rest = p.substring(prefix.length).split('/');
              rest.length > 1 ? folders.add(rest.first) : names.add(rest.first);
            }
            return ListView(children: [
              for (final d in folders)
                ListTile(
                  leading: const Icon(Icons.folder, color: sky),
                  title: Text(d),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => FilesScreen(widget.gh, widget.repo, widget.branch,
                              dir: '$prefix$d', all: s.data))),
                ),
              for (final n in names)
                ListTile(
                  leading: Icon(n.endsWith('.dart') ? Icons.code : Icons.description_outlined,
                      color: n.endsWith('.dart') ? amber : muted),
                  title: Text(n),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => EditorScreen(
                              widget.gh, widget.repo, widget.branch, '$prefix$n'))),
                ),
            ]);
          },
        ),
      );
}

class CodeController extends TextEditingController {
  bool dart = false;
  static final _token = RegExp(
      r'''(//[^\n]*)|('(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*")|\b(abstract|as|async|await|break|case|catch|class|const|continue|default|do|else|enum|extends|false|final|finally|for|if|implements|import|in|is|late|new|null|required|return|static|super|switch|this|throw|true|try|var|void|while|with|yield)\b|\b([A-Z]\w*)\b|\b(\d+(?:\.\d+)?)\b''');

  @override
  TextSpan buildTextSpan(
      {required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (!dart || text.length > 30000) return TextSpan(style: style, text: text);
    const colors = [muted, mint, sky, amber, coral];
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _token.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
      final g = [1, 2, 3, 4, 5].firstWhere((i) => m[i] != null);
      spans.add(TextSpan(text: m[0], style: TextStyle(color: colors[g - 1])));
      last = m.end;
    }
    spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen(this.gh, this.repo, this.branch, this.path, {super.key});
  final GitHub gh;
  final String repo, branch, path;
  @override
  State<EditorScreen> createState() => _EditorState();
}

class _EditorState extends State<EditorScreen> {
  final code = CodeController();
  final undo = UndoHistoryController();
  String original = '', sha = '';
  String? error;
  bool loading = true, crlf = false, committing = false;
  Timer? timer;

  bool get dirty => !loading && sha.isNotEmpty && code.text != original;

  @override
  void initState() {
    super.initState();
    code.dart = widget.path.endsWith('.dart');
    load();
  }

  Future<void> load() async {
    try {
      final (text, remote) = await widget.gh.readFile(widget.repo, widget.path, widget.branch);
      crlf = text.contains('\r\n');
      original = text.replaceAll('\r\n', '\n');
      sha = remote;
      code.text = original;
      final d = await draftFile(widget.repo, widget.branch, widget.path);
      if (await d.exists()) {
        final j = jsonDecode(await d.readAsString());
        code.text = j['text'];
        // Keep the draft's base so a commit cannot silently overwrite newer changes.
        sha = j['sha'];
        if (sha != remote) error = 'This file changed on GitHub. Copy your edits, then discard the draft.';
      }
      code.addListener(changed);
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  void changed() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 600), saveDraft);
    setState(() {});
  }

  Future<void> saveDraft() async {
    final text = code.text, base = sha, clean = text == original;
    final d = await draftFile(widget.repo, widget.branch, widget.path);
    if (clean) {
      if (await d.exists()) await d.delete();
    } else {
      await d.parent.create(recursive: true);
      await d.writeAsString(jsonEncode({'sha': base, 'text': text}));
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    if (!loading && sha.isNotEmpty) saveDraft();
    super.dispose();
  }

  Future<void> discard() async {
    timer?.cancel();
    final d = await draftFile(widget.repo, widget.branch, widget.path);
    if (await d.exists()) await d.delete();
    code.removeListener(changed);
    sha = '';
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    await load();
  }

  Future<void> commit() async {
    final message = TextEditingController(text: 'Update ${widget.path.split('/').last}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Commit to ${widget.branch}'),
        content: TextField(controller: message, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Commit & push')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      committing = true;
      error = null;
    });
    try {
      final text = code.text;
      sha = await widget.gh.commit(widget.repo, widget.path, widget.branch,
          crlf ? text.replaceAll('\n', '\r\n') : text, sha, message.text);
      original = text;
      await saveDraft();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Pushed. Build the project to try it.')));
      }
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => committing = false);
  }

  void insert(String s) {
    final v = code.value;
    if (!v.selection.isValid) return;
    code.value = v.copyWith(
        text: v.text.replaceRange(v.selection.start, v.selection.end, s),
        selection: TextSelection.collapsed(offset: v.selection.start + s.length),
        composing: TextRange.empty);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('${dirty ? '● ' : ''}${widget.path.split('/').last}',
              style: const TextStyle(fontSize: 17)),
          actions: [
            ValueListenableBuilder(
              valueListenable: undo,
              builder: (_, v, __) => Row(children: [
                IconButton(
                    onPressed: v.canUndo ? undo.undo : null, icon: const Icon(Icons.undo)),
                IconButton(
                    onPressed: v.canRedo ? undo.redo : null, icon: const Icon(Icons.redo)),
              ]),
            ),
            IconButton(
                tooltip: 'Discard draft',
                onPressed: dirty ? discard : null,
                icon: const Icon(Icons.restore)),
            IconButton(
                tooltip: 'Commit and push',
                onPressed: dirty && !committing ? commit : null,
                icon: const Icon(Icons.cloud_upload)),
          ],
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: Column(children: [
                  if (committing) const LinearProgressIndicator(),
                  if (error != null)
                    Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(error!, style: const TextStyle(color: coral))),
                  if (sha.isNotEmpty) ...[
                    Expanded(
                      child: TextField(
                        controller: code,
                        undoController: undo,
                        expands: true,
                        maxLines: null,
                        autocorrect: false,
                        enableSuggestions: false,
                        smartQuotesType: SmartQuotesType.disabled,
                        smartDashesType: SmartDashesType.disabled,
                        textAlignVertical: TextAlignVertical.top,
                        style: TextStyle(
                            fontFamily: 'monospace', fontSize: fontSize.value, height: 1.45),
                        decoration: const InputDecoration(filled: false, border: InputBorder.none,
                            contentPadding: EdgeInsets.all(12)),
                      ),
                    ),
                    Container(
                      color: panel,
                      height: 48,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        TextButton(onPressed: () => insert('  '), child: const Text('Tab')),
                        for (final s in '{ } ( ) [ ] ; : , . = \' " < > ! ? _ \$ /'.split(' '))
                          TextButton(onPressed: () => insert(s), child: Text(s)),
                      ]),
                    ),
                  ],
                ]),
              ),
      );
}
