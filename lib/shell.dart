import 'package:flutter/material.dart';
import 'downloads.dart';
import 'github.dart';
import 'screens.dart';
import 'settings.dart';

class Shell extends StatefulWidget {
  const Shell(this.gh, {super.key});
  final GitHub gh;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => PopScope(
        canPop: tab == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => tab = 0);
        },
        child: Scaffold(
          body: [ReposScreen(widget.gh), const DownloadsScreen(), SettingsScreen(widget.gh)][tab],
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.folder_outlined),
                  selectedIcon: Icon(Icons.folder),
                  label: 'Projects'),
              NavigationDestination(
                  icon: Icon(Icons.download_outlined),
                  selectedIcon: Icon(Icons.download),
                  label: 'Downloads'),
              NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: 'Settings'),
            ],
          ),
        ),
      );
}
