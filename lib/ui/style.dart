import 'package:flutter/material.dart';
import '../utils/strings.dart';

/// Shared look of Hawa v6: night-blue glass cards, large clear type.
class Hw {
  static const ink = Colors.white;
  static const soft = Color(0xD9FFFFFF); // ~85 %
  static const faint = Color(0x99FFFFFF); // ~60 %
  static const card = Color(0x1FFFFFFF); // translucent glass
  static const cardDeep = Color(0x33101830);
  static const border = Color(0x24FFFFFF);
  static const accent = Color(0xFF7FB8FF);
  static const rain = Color(0xFF5AA9FF);
  static const bg = Color(0xFF0C1226);

  /// Arabic-script languages use the bundled Vazirmatn font (Pashto letters ښ ټ ډ ړ ږ ګ ڼ ۍ ې ئ).
  static String? get family => S.rtl ? 'Vazirmatn' : null;

  /// Big numbers (temperatures) always use Vazirmatn's thin weights, in every language.
  static const numFamily = 'Vazirmatn';

  static TextStyle t(double size, {FontWeight w = FontWeight.w500, Color c = ink, double? h}) =>
      TextStyle(fontSize: size, fontWeight: w, color: c, height: h, fontFamily: family);

  static TextStyle num(double size, {FontWeight w = FontWeight.w300, Color c = ink, double? h, double ls = 0}) =>
      TextStyle(
          fontSize: size, fontWeight: w, color: c, height: h, fontFamily: numFamily, letterSpacing: ls);

  /// Temperature colour scale (°C), interpolated: violet (cold) → teal → yellow → red (hot).
  static const _stops = <double>[-20, -10, 0, 10, 20, 28, 35, 42];
  static const _cols = <Color>[
    Color(0xFF8E7CFF),
    Color(0xFF7FA7FF),
    Color(0xFF8FD3FF),
    Color(0xFF7FE0C3),
    Color(0xFFC8E86B),
    Color(0xFFFFC75A),
    Color(0xFFFF8F4A),
    Color(0xFFFF5A5A),
  ];

  static Color tempColor(double c) {
    if (c <= _stops.first) return _cols.first;
    if (c >= _stops.last) return _cols.last;
    for (int i = 1; i < _stops.length; i++) {
      if (c <= _stops[i]) {
        final t = (c - _stops[i - 1]) / (_stops[i] - _stops[i - 1]);
        return Color.lerp(_cols[i - 1], _cols[i], t)!;
      }
    }
    return _cols.last;
  }
}

/// Rounded translucent card used everywhere on the home screen.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double? height;
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.height});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        // Soft "glass": a light sheen at the top fading down, thin bright edge.
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x26FFFFFF), Color(0x14FFFFFF)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Hw.border),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(26), onTap: onTap, child: box),
    );
  }
}

/// Small card heading: icon + title (start-aligned, so it sits on the right in RTL).
class CardTitle extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Widget? trailing;
  const CardTitle(this.text, {super.key, this.icon, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      if (icon != null) ...[
        Icon(icon, size: 18, color: Hw.faint),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: Text(text,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: Hw.t(15, w: FontWeight.w600, c: Hw.soft)),
      ),
      if (trailing != null) trailing!,
    ]);
  }
}
