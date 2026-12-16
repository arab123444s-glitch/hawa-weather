import 'dart:ui';
import 'package:flutter/material.dart';

/// Frosted-glass card used for every section.
class GlassCard extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final Widget child;
  final EdgeInsets padding;
  const GlassCard({super.key, this.title, this.icon, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) ...[
              Row(children: [
                if (icon != null) Icon(icon, size: 16, color: Colors.white70),
                if (icon != null) const SizedBox(width: 6),
                Text(title!, style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 12),
            ],
            child,
          ]),
        ),
      ),
    );
  }
}
