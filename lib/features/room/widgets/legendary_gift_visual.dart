import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cosmetic_effect_widgets.dart';

class LegendaryGiftVisual extends StatefulWidget {
  const LegendaryGiftVisual({
    super.key,
    required this.assetKey,
    this.fallbackAssetKey = '',
    this.imageUrl = '',
    this.durationMs = 4000,
    this.size = 0,
  });

  final String assetKey;
  final String fallbackAssetKey;
  final String imageUrl;
  final int durationMs;
  final int size;

  @override
  State<LegendaryGiftVisual> createState() => _LegendaryGiftVisualState();
}

class _LegendaryGiftVisualState extends State<LegendaryGiftVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _motionAllowed = true;

  bool get _isRocketOrFire {
    final k = '${widget.assetKey} ${widget.imageUrl}'.toLowerCase();
    return k.contains('rocket') ||
        k.contains('jet') ||
        k.contains('plane') ||
        k.contains('dragon') ||
        k.contains('fire') ||
        k.contains('صاروخ') ||
        k.contains('تنين');
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.durationMs.clamp(1200, 12000)),
    )..forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant LegendaryGiftVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.durationMs != widget.durationMs) {
      _controller.duration =
          Duration(milliseconds: widget.durationMs.clamp(1200, 12000));
    }
    if (oldWidget.assetKey != widget.assetKey ||
        oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.durationMs != widget.durationMs) {
      _controller.forward(from: 0);
    }
    _syncMotion();
  }

  void _syncMotion() {
    _motionAllowed = TickerMode.of(context) &&
        !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    if (!_motionAllowed && _controller.isAnimating) _controller.stop();
    if (_motionAllowed && _controller.value < 1 && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, limits) {
        final available =
            limits.maxWidth.isFinite ? limits.maxWidth : 360.0;
        final wanted =
            widget.size <= 0 ? available * .86 : widget.size.toDouble();
        final width = math.min(available, wanted.clamp(160.0, 440.0)).toDouble();
        final isRocket = _isRocketOrFire;

        final giftArt = CosmeticAssetVisual(
          assetKey: widget.assetKey,
          imageUrl: widget.imageUrl,
          fallbackAssetKey: widget.fallbackAssetKey,
          fit: BoxFit.contain,
        );

        if (!_motionAllowed) {
          return Center(
            child: SizedBox(width: width, height: width, child: giftArt),
          );
        }

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final appear = (t / .16).clamp(0.0, 1.0);
            final disappear = ((1 - t) / .16).clamp(0.0, 1.0);
            final alpha = math.min(appear, disappear);

            // حركة دخول سينمائية مع نبضة انفجار في المنتصف
            final pop = Curves.easeOutBack.transform(appear);
            final boomPulse = t > 0.25 && t < 0.55
                ? math.sin(((t - 0.25) / 0.30) * math.pi) * 0.14
                : 0.0;
            final scale = (0.45 + 0.55 * pop) + boomPulse;

            // حركة طيران لأعلى للصاروخ قبل الانفجار
            final double dy = isRocket
                ? (t < 0.32
                    ? (1 - (t / 0.32)) * 130.0
                    : math.sin(t * math.pi * 4) * 6.0)
                : math.sin(t * math.pi * 3) * 8.0;

            return Opacity(
              opacity: alpha,
              child: SizedBox(
                width: width * 1.25,
                height: width * 1.25,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // طبقة الشرر والموجات الانفجارية والأشعة
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _CinematicGiftVfxPainter(
                          progress: t,
                          isRocket: isRocket,
                        ),
                      ),
                    ),
                    // مجسم الهدية الرئيسي
                    Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: scale,
                        child: SizedBox(
                          width: width * 0.78,
                          height: width * 0.78,
                          child: giftArt,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CinematicGiftVfxPainter extends CustomPainter {
  const _CinematicGiftVfxPainter({
    required this.progress,
    required this.isRocket,
  });

  final double progress;
  final bool isRocket;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.5;

    final primary =
        isRocket ? const Color(0xFFFF6B2B) : const Color(0xFFFFD54A);
    final secondary =
        isRocket ? const Color(0xFFFFD54A) : const Color(0xFFB36BFF);

    // 1. هالة ضوئية خلفية متوهجة
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primary.withOpacity(0.45 * (1 - progress * 0.4)),
          secondary.withOpacity(0.22 * (1 - progress * 0.5)),
          Colors.transparent,
        ],
        stops: const [0.05, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: maxR));
    canvas.drawCircle(center, maxR, glowPaint);

    // 2. أشعة ضوئية دوارة خلف الهدية
    final rayPaint = Paint()
      ..color = const Color(0xFFFFE58F).withOpacity(0.16)
      ..style = PaintingStyle.fill;
    const rayCount = 12;
    for (int i = 0; i < rayCount; i++) {
      final baseAngle = (i * (2 * math.pi / rayCount)) + progress * 1.8;
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(
          center.dx + math.cos(baseAngle - 0.06) * maxR * 0.95,
          center.dy + math.sin(baseAngle - 0.06) * maxR * 0.95,
        )
        ..lineTo(
          center.dx + math.cos(baseAngle + 0.06) * maxR * 0.95,
          center.dy + math.sin(baseAngle + 0.06) * maxR * 0.95,
        )
        ..close();
      canvas.drawPath(path, rayPaint);
    }

    // 3. موجتان انفجاريتان متوسعتان (Shockwaves)
    for (int w = 0; w < 2; w++) {
      final waveT = ((progress * 1.6) - w * 0.28).clamp(0.0, 1.0);
      if (waveT > 0 && waveT < 1) {
        final ringPaint = Paint()
          ..color = (w == 0 ? primary : secondary).withOpacity((1 - waveT) * 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1 - waveT) * 5.0;
        canvas.drawCircle(center, maxR * (0.2 + waveT * 0.8), ringPaint);
      }
    }

    // 4. وميض انفجار الصاروخ في المنتصف
    if (isRocket && progress > 0.26 && progress < 0.52) {
      final flashT = ((progress - 0.26) / 0.26).clamp(0.0, 1.0);
      final flashAlpha = math.sin(flashT * math.pi) * 0.75;
      final flashPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withOpacity(flashAlpha),
            const Color(0xFFFF9F43).withOpacity(flashAlpha * 0.6),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: maxR * 0.85));
      canvas.drawCircle(center, maxR * 0.85, flashPaint);
    }

    // 5. تطاير 36 شرارة ونجمة ذهبية ونارية للخارج
    const sparkCount = 36;
    for (int i = 0; i < sparkCount; i++) {
      final seed = (i * 1.6180339) % 1.0;
      final angle = (i * (2 * math.pi / sparkCount)) + seed * 0.5;
      final burstT = ((progress - 0.12) / 0.88).clamp(0.0, 1.0);
      if (burstT <= 0) continue;

      final dist = maxR * (0.15 + burstT * (0.55 + seed * 0.45));
      final gravity = burstT * burstT * 26.0;
      final px = center.dx + math.cos(angle) * dist;
      final py = center.dy + math.sin(angle) * dist + gravity;

      final sparkAlpha = (1.0 - burstT).clamp(0.0, 1.0);
      final sparkColor = i % 3 == 0
          ? const Color(0xFFFFD54A)
          : (i % 3 == 1 ? primary : Colors.white);

      final sparkPaint = Paint()
        ..color = sparkColor.withOpacity(sparkAlpha * 0.92)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6 * (1 - burstT * 0.5);

      // ذيل الشرارة
      final tailDist = math.max(0.0, dist - 14.0 * (1 - burstT * 0.5));
      final tx = center.dx + math.cos(angle) * tailDist;
      final ty = center.dy + math.sin(angle) * tailDist + gravity;
      canvas.drawLine(Offset(tx, ty), Offset(px, py), sparkPaint);
      canvas.drawCircle(Offset(px, py), 2.4 * (1 - burstT * 0.4), sparkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CinematicGiftVfxPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isRocket != isRocket;
  }
}
