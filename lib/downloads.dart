import 'dart:io';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'main.dart';
import 'screens.dart';

Future<List<File>> savedApks() async => (await getTemporaryDirectory())
    .listSync()
    .whereType<File>()
    .where((f) => f.path.endsWith('.apk'))
    .toList()
  ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});
  @override
  State<DownloadsScreen> createState() => _DownloadsState();
}

class _DownloadsState extends State<DownloadsScreen> {
  late Future<List<File>> files = savedApks();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Downloads')),
        body: FutureBuilder<List<File>>(
          future: files,
          builder: (_, s) {
            final list = s.data ?? [];
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (list.isEmpty)
                const Text('No saved APKs. Download one from a project’s build history.',
                    style: soft),
              for (final f in list)
                Card(
                  color: panel,
                  child: ListTile(
                    leading: const Icon(Icons.android, color: mint),
                    title: Text(File('${f.path}.txt').existsSync()
                        ? File('${f.path}.txt').readAsStringSync()
                        : f.uri.pathSegments.last),
                    subtitle: Text(
                        '${(f.lengthSync() / 1048576).toStringAsFixed(1)} MB · ${f.lastModifiedSync().toString().substring(0, 16)}\nTap to install',
                        style: soft),
                    onTap: () => OpenFilex.open(f.path),
                    trailing: IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await f.delete();
                        if (mounted) {
                          setState(() {
                            files = savedApks();
                          });
                        }
                      },
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}
