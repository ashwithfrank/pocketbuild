import 'package:flutter/material.dart';
import 'screens.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen(this.next, {super.key});
  final Widget next;
  @override
  State<SplashScreen> createState() => _SplashState();
}

class _SplashState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: 1500), () {
      if (mounted) go(context, widget.next);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, v, child) => Column(mainAxisSize: MainAxisSize.min, children: [
              Transform.translate(
                  offset: Offset(0, 24 * (1 - v)),
                  child: Image.asset('assets/logo.png', width: 144)),
              SizedBox(height: 16),
              Opacity(opacity: v, child: Text('PocketBuild', style: big)),
            ]),
          ),
        ),
      );
}
