import 'package:flutter/material.dart';
import 'github.dart';
import 'jobs.dart';
import 'screens.dart';
import 'settings.dart';
import 'shell.dart';
import 'splash.dart';
import 'theme.dart';

export 'theme.dart';

void _rebuild(Element e) {
  e.markNeedsBuild();
  e.visitChildren(_rebuild);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gh = GitHub();
  try {
    await gh.load();
    await loadFontSize();
    await loadTheme();
  } catch (_) {}
  runApp(App(gh));
}

class App extends StatefulWidget {
  const App(this.gh, {super.key});
  final GitHub gh;
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  late final Widget home =
      SplashScreen(widget.gh.token == null ? LoginScreen(widget.gh) : Shell(widget.gh));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeMode.addListener(refresh);
  }

  @override
  void didChangePlatformBrightness() => refresh();

  /// Colours are read directly by widgets, so every open screen must rebuild.
  void refresh() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (context as Element).visitChildren(_rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    final system = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    dark = themeMode.value == ThemeMode.dark ||
        (themeMode.value == ThemeMode.system && system == Brightness.dark);
    return MaterialApp(
        title: 'PocketBuild',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        navigatorKey: navKey,
        builder: (_, child) => Stack(children: [child!, JobCard(widget.gh)]),
        home: home);
  }
}
