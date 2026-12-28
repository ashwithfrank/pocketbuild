import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _store = FlutterSecureStorage();
final themeMode = ValueNotifier(ThemeMode.system);
bool dark = false;

Color _pick(int light, int night) => Color(dark ? night : light);
Color get ink => _pick(0xFFFFF6E5, 0xFF15151C); // page
Color get panel => _pick(0xFFFFFFFF, 0xFF23232E); // cards
Color get fg => _pick(0xFF111111, 0xFFF5F1E8); // text and borders
Color get muted => _pick(0xFF55525C, 0xFFB5B1C0);
Color get sky => _pick(0xFF1F4FD8, 0xFF7CC7FF);
Color get amber => _pick(0xFFA35C00, 0xFFFFD23F);
Color get mint => _pick(0xFF0B7A45, 0xFF6BF0A6);
Color get coral => _pick(0xFFC4224A, 0xFFFF7A90);
const pop = Color(0xFFFFD23F), black = Color(0xFF111111);

Future<void> loadTheme() async {
  final v = await _store.read(key: 'theme');
  themeMode.value = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
}

Future<void> setTheme(ThemeMode m) async {
  themeMode.value = m;
  await _store.write(key: 'theme', value: m.name);
}

/// Thick border with a hard offset shadow. Tappable cards sink into the shadow.
class Brutal extends StatefulWidget {
  const Brutal(
      {required this.child,
      this.margin = const EdgeInsets.only(bottom: 14),
      this.tappable = true,
      super.key});
  final Widget child;
  final EdgeInsets margin;
  final bool tappable;
  @override
  State<Brutal> createState() => _BrutalState();
}

class _BrutalState extends State<Brutal> {
  bool down = false;
  Offset start = Offset.zero;
  DateTime pressed = DateTime.now();

  void press(bool v) {
    if (widget.tappable && mounted && down != v) setState(() => down = v);
  }

  /// Holds the pressed look long enough to be seen on a quick tap.
  Future<void> release() async {
    final shown = DateTime.now().difference(pressed).inMilliseconds;
    if (shown < 110) await Future.delayed(Duration(milliseconds: 110 - shown));
    press(false);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (e) {
          start = e.position;
          pressed = DateTime.now();
          press(true);
        },
        onPointerMove: (e) {
          if ((e.position - start).distance > 12) press(false); // scrolling
        },
        onPointerUp: (_) => release(),
        onPointerCancel: (_) => press(false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          margin: widget.margin,
          transform: Matrix4.translationValues(down ? 4 : 0, down ? 4 : 0, 0),
          decoration: BoxDecoration(
            color: panel,
            border: Border.all(color: fg, width: 2.5),
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(color: dark ? pop : black, offset: down ? Offset.zero : const Offset(4, 4))
            ],
          ),
          child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(6),
              child: widget.child),
        ),
      );
}

ThemeData appTheme() {
  final side = BorderSide(color: fg, width: 2.5);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: side);
  OutlineInputBorder input(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c, width: 2.5));
  const bold = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
            seedColor: pop, brightness: dark ? Brightness.dark : Brightness.light)
        .copyWith(surface: ink, onSurface: fg, primary: sky, onPrimary: ink, error: coral),
    scaffoldBackgroundColor: ink,
    appBarTheme: AppBarTheme(
        backgroundColor: ink,
        scrolledUnderElevation: 0,
        shape: Border(bottom: side),
        titleTextStyle: TextStyle(color: fg, fontSize: 22, fontWeight: FontWeight.w900)),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: pop,
            foregroundColor: black,
            minimumSize: const Size.fromHeight(54),
            side: side,
            shape: shape,
            textStyle: bold)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: fg, side: side, shape: shape)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: fg)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: pop, foregroundColor: black, elevation: 0, shape: shape),
    dialogTheme: DialogThemeData(backgroundColor: panel, shape: shape),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: panel, shape: shape),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: panel,
        indicatorColor: pop,
        indicatorShape: shape,
        iconTheme: WidgetStateProperty.resolveWith((s) =>
            IconThemeData(color: s.contains(WidgetState.selected) ? black : fg))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: panel, enabledBorder: input(fg), focusedBorder: input(sky)),
  );
}
