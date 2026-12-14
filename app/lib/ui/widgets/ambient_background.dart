import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 没设背景图时显示的暗色涌动背景：深蓝底 + 三团低亮度光斑缓慢漂移。
/// 只在 AppSettings.bgImage == null 时由 main.dart 挂上。
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _GlowPainter(_controller.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  final double t;
  _GlowPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0A1B2C), Color(0xFF05080D), Color(0xFF020406)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bg);

    void blob(double cx, double cy, double r, Color core) {
      final center = Offset(cx, cy);
      final p = Paint()
        ..shader = RadialGradient(
          colors: [core, core.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: r))
        ..blendMode = BlendMode.plus;
      canvas.drawCircle(center, r, p);
    }

    final a = t * 2 * math.pi;
    blob(
      size.width * (0.10 + 0.14 * (0.5 + 0.5 * math.sin(a))),
      size.height * (0.08 + 0.10 * (0.5 + 0.5 * math.cos(a))),
      size.width * 0.80,
      const Color(0xFF2C82B4).withValues(alpha: 0.30),
    );
    blob(
      size.width * (0.90 + 0.10 * (0.5 - 0.5 * math.sin(a))),
      size.height * (0.88 + 0.10 * (0.5 - 0.5 * math.cos(a))),
      size.width * 0.75,
      const Color(0xFF226496).withValues(alpha: 0.28),
    );
    blob(
      size.width * (0.50 + 0.12 * math.sin(a + 1.2)),
      size.height * (0.48 + 0.10 * math.cos(a + 0.6)),
      size.width * 0.55,
      const Color(0xFF3CB4DC).withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant _GlowPainter oldDelegate) =>
      oldDelegate.t != t;
}
