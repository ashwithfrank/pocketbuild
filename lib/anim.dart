import 'package:flutter/material.dart';

/// Fades and slides its child in, a little later for each [index].
class Appear extends StatelessWidget {
  const Appear({required this.child, this.index = 0, super.key});
  final Widget child;
  final int index;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 250 + 60 * index.clamp(0, 8)),
        curve: Curves.easeOutBack,
        child: child,
        builder: (_, v, c) => Opacity(
            opacity: v.clamp(0.0, 1.0),
            child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: c)),
      );
}

