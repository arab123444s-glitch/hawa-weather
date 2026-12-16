import 'dart:math';
import 'package:flutter/material.dart';

/// Opening transition: continues the native splash (brand colour + logo),
/// then a circle of sky grows out of the logo to reveal the app.
class IntroReveal extends StatefulWidget {
  final Widget child;
  const IntroReveal({super.key, required this.child});

  @override
  State<IntroReveal> createState() => _IntroRevealState();
}

class _IntroRevealState extends State<IntroReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(() => _done = true);
    });
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOutCubic.transform(_c.value);
          final size = MediaQuery.sizeOf(context);
          final maxR = sqrt(size.width * size.width + size.height * size.height) / 2 + 20;
          final logoT = Curves.easeIn.transform((_c.value * 1.6).clamp(0.0, 1.0));
          return IgnorePointer(
            ignoring: _c.value > 0.6,
            child: Stack(fit: StackFit.expand, children: [
              ClipPath(
                clipper: _HoleClipper(maxR * t),
                child: const ColoredBox(color: Color(0xFF14206A)),
              ),
              Center(
                child: Opacity(
                  opacity: 1 - logoT,
                  child: Transform.scale(
                    scale: 1 + logoT * 0.6,
                    child: Image.asset('assets/brand/logo.png', width: 104, height: 104),
                  ),
                ),
              ),
            ]),
          );
        },
      ),
    ]);
  }
}

class _HoleClipper extends CustomClipper<Path> {
  final double r;
  _HoleClipper(this.r);
  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: r));
  @override
  bool shouldReclip(covariant _HoleClipper old) => old.r != r;
}
