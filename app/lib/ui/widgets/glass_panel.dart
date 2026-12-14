import 'dart:ui';

import 'package:flutter/material.dart';

/// 统一的大卡片：渐变蓝 + 毛玻璃 + 细亮边。
class GlassPanel extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final bool blur;

  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 26,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.blur = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget panel = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        enabled: blur,
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x3358B4E0), Color(0x14FFFFFF), Color(0x08FFFFFF)],
            ),
            border: Border.all(color: const Color(0x1FFFFFFF)),
          ),
          child: child,
        ),
      ),
    );
    if (margin != null) panel = Padding(padding: margin!, child: panel);
    return panel;
  }
}
