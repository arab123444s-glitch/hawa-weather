import 'dart:math';
import 'package:flutter/material.dart';
import '../utils/wmo.dart';

/// Hand-drawn, colourful weather icon (sun, moon, clouds, rain, snow, fog, storm).
/// Pure vector — crisp at any size, no image assets.
class WxIcon extends StatelessWidget {
  final int code;
  final bool day;
  final double size;
  const WxIcon(this.code, {super.key, this.day = true, this.size = 28});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _WxPainter(Wmo.sky(code), day, Wmo.intensity(code))),
      );
}

class _WxPainter extends CustomPainter {
  final Sky sky;
  final bool day;
  final double intensity;
  _WxPainter(this.sky, this.day, this.intensity);

  static const _sun = Color(0xFFFFC94D);
  static const _moon = Color(0xFFF3EFD8);
  static const _cloud = Color(0xFFF4F7FC);
  static const _cloudDark = Color(0xFFB9C3D3);
  static const _drop = Color(0xFF6CB6FF);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width;
    switch (sky) {
      case Sky.clear:
        day ? _drawSun(c, Offset(w * .5, w * .5), w * .24, rays: true) : _drawMoon(c, Offset(w * .5, w * .5), w * .32);
        break;
      case Sky.partly:
        day
            ? _drawSun(c, Offset(w * .36, w * .36), w * .19, rays: true)
            : _drawMoon(c, Offset(w * .36, w * .36), w * .24);
        _drawCloud(c, Rect.fromLTWH(w * .18, w * .40, w * .78, w * .44), _cloud);
        break;
      case Sky.cloudy:
        _drawCloud(c, Rect.fromLTWH(w * .02, w * .22, w * .62, w * .36), _cloudDark);
        _drawCloud(c, Rect.fromLTWH(w * .16, w * .34, w * .82, w * .46), _cloud);
        break;
      case Sky.fog:
        _drawCloud(c, Rect.fromLTWH(w * .12, w * .14, w * .76, w * .42), _cloud);
        final p = Paint()
          ..color = _cloudDark
          ..strokeWidth = w * .07
          ..strokeCap = StrokeCap.round;
        c.drawLine(Offset(w * .14, w * .68), Offset(w * .86, w * .68), p);
        c.drawLine(Offset(w * .26, w * .84), Offset(w * .74, w * .84), p);
        break;
      case Sky.drizzle:
      case Sky.rain:
        _drawCloud(c, Rect.fromLTWH(w * .08, w * .10, w * .84, w * .48), _cloud);
        final n = sky == Sky.drizzle ? 2 : (intensity >= .9 ? 4 : 3);
        for (int i = 0; i < n; i++) {
          final x = w * (.30 + i * (.44 / max(1, n - 1)));
          _drawDrop(c, Offset(x, w * (.72 + (i.isOdd ? .1 : 0))), w * (sky == Sky.drizzle ? .06 : .085));
        }
        break;
      case Sky.snow:
        _drawCloud(c, Rect.fromLTWH(w * .08, w * .10, w * .84, w * .48), _cloud);
        for (int i = 0; i < 3; i++) {
          _drawFlake(c, Offset(w * (.30 + i * .2), w * (.74 + (i.isOdd ? .1 : 0))), w * .07);
        }
        break;
      case Sky.storm:
        _drawCloud(c, Rect.fromLTWH(w * .06, w * .08, w * .88, w * .50), const Color(0xFF9AA5B8));
        final bolt = Path()
          ..moveTo(w * .54, w * .50)
          ..lineTo(w * .38, w * .76)
          ..lineTo(w * .50, w * .76)
          ..lineTo(w * .42, w * .97)
          ..lineTo(w * .66, w * .68)
          ..lineTo(w * .53, w * .68)
          ..lineTo(w * .62, w * .50)
          ..close();
        c.drawPath(bolt, Paint()..color = const Color(0xFFFFD54F));
        break;
    }
  }

  void _drawSun(Canvas c, Offset o, double r, {bool rays = false}) {
    c.drawCircle(o, r * 1.7, Paint()..color = _sun.withValues(alpha: .18));
    if (rays) {
      final p = Paint()
        ..color = _sun
        ..strokeWidth = r * .22
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 8; i++) {
        final a = i * pi / 4;
        c.drawLine(o + Offset(cos(a), sin(a)) * r * 1.35, o + Offset(cos(a), sin(a)) * r * 1.75, p);
      }
    }
    c.drawCircle(o, r, Paint()..color = _sun);
  }

  void _drawMoon(Canvas c, Offset o, double r) {
    final full = Path()..addOval(Rect.fromCircle(center: o, radius: r));
    final cut = Path()..addOval(Rect.fromCircle(center: o + Offset(r * .55, -r * .35), radius: r * .9));
    c.drawCircle(o, r * 1.35, Paint()..color = _moon.withValues(alpha: .10));
    c.drawPath(Path.combine(PathOperation.difference, full, cut), Paint()..color = _moon);
  }

  void _drawCloud(Canvas c, Rect r, Color col) {
    final p = Paint()..color = col;
    final h = r.height;
    final base = RRect.fromRectAndRadius(
        Rect.fromLTWH(r.left, r.top + h * .45, r.width, h * .55), Radius.circular(h * .3));
    c.drawRRect(base, p);
    c.drawCircle(Offset(r.left + r.width * .32, r.top + h * .55), h * .38, p);
    c.drawCircle(Offset(r.left + r.width * .60, r.top + h * .42), h * .46, p);
  }

  void _drawDrop(Canvas c, Offset o, double r) {
    final path = Path()
      ..moveTo(o.dx, o.dy - r * 1.8)
      ..quadraticBezierTo(o.dx + r * 1.1, o.dy - r * .2, o.dx, o.dy + r)
      ..quadraticBezierTo(o.dx - r * 1.1, o.dy - r * .2, o.dx, o.dy - r * 1.8);
    c.drawPath(path, Paint()..color = _drop);
  }

  void _drawFlake(Canvas c, Offset o, double r) {
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = r * .32
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final a = i * pi / 3;
      c.drawLine(o - Offset(cos(a), sin(a)) * r, o + Offset(cos(a), sin(a)) * r, p);
    }
  }

  @override
  bool shouldRepaint(_WxPainter o) => o.sky != sky || o.day != day || o.intensity != intensity;
}
