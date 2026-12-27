import 'package:flutter/material.dart';
import 'github.dart';
import 'screens.dart';
import 'settings.dart';
import 'shell.dart';
import 'splash.dart';

const ink = Color(0xFF101A33), panel = Color(0xFF1A2747), sky = Color(0xFF6FD3FF);
const amber = Color(0xFFFFC857), mint = Color(0xFF63E6A8), coral = Color(0xFFFF7A7A);
const muted = Color(0xFF9DABCB);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final gh = GitHub();
  try {
    await gh.load();
    await loadFontSize();
  } catch (_) {}
  runApp(MaterialApp(
    title: 'PocketBuild',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: sky, brightness: Brightness.dark)
          .copyWith(surface: ink, primary: sky, onPrimary: ink, error: coral),
      scaffoldBackgroundColor: ink,
      appBarTheme: const AppBarTheme(backgroundColor: ink, scrolledUnderElevation: 0),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: panel, indicatorColor: Color(0xFF2C4673)),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: panel,
        border: OutlineInputBorder(
            borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(14))),
      ),
    ),
    home: SplashScreen(gh.token == null ? LoginScreen(gh) : Shell(gh)),
  ));
}
