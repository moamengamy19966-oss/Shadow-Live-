import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'cosmetic_effect_widgets.dart';

class LegendaryGiftVisual extends StatefulWidget {
  const LegendaryGiftVisual({
    super.key,
    required this.assetKey,
    this.fallbackAssetKey = '',
    this.imageUrl = '',
    this.durationMs = 4500,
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
  int _lastHapticStep = 0;

  bool get _isRocketOrFire {
    final k = '${widget.assetKey} ${widget.imageUrl}'.toLowerCase();
    return k.contains('rocket') ||
        k.contains('jet') ||
        k.contains('plane') ||
        k.contains('dragon') ||
        k.contains('fire') ||
        k.contains('صاروخ') ||
        k.contains('نار');
  }

  @override
  void initState() {
    super.initState();
    final totalMs = _isRocketOrFire
        ? math.max(widget.durationMs, 4800)
        : widget.durationMs.clamp(1500, 12000);

    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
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
    if (oldWidget.assetKey != widget.assetKey ||
        oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.durationMs != widget.durationMs) {
      _lastHapticStep = 0;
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
    final screenSize = MediaQuery.of(context).size;
    final screenW = screenSize.width;
    final screenH = screenSize.height;
    final isRocket = _isRocketOrFire;

        final giftArt = RepaintBoundary(
      child: CosmeticAssetVisual(
        assetKey: widget.assetKey,
        imageUrl: widget.imageUrl,
        fallbackAssetKey: widget.fallbackAssetKey,
        fit: BoxFit.cover,
      ),
    );

    if (!_motionAllowed) {
      return SizedBox(width: screenW, height: screenH, child: giftArt);
    }

    return AnimatedBuilder(
      animation: _controller,
      child: giftArt,
      builder: (context, cachedGiftArt) {
        final t = _controller.value;

        if (isRocket) {
          if (t < 0.42) {
            final stepProgress = t / 0.42;
            final count = 3 - (stepProgress * 3).floor().clamp(0, 2);
            final subT = (stepProgress * 3) % 1.0;
            final pulseScale = 1.4 - (subT * 0.4);

            if (_lastHapticStep != count) {
              _lastHapticStep = count;
              HapticFeedback.selectionClick();
            }

            return SizedBox(
              width: screenW,
              height: screenH,
              child: Container(
                color: Colors.black.withValues(alpha: 0.45),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.scale(
                        scale: pulseScale,
                        child: Text(
                          '$count',
                          style: const TextStyle(
                            fontSize: 115,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFFFD54F),
                            shadows: [
                              Shadow(color: Colors.deepOrange, blurRadius: 35),
                              Shadow(color: Colors.white, blurRadius: 10),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'الصاروخ جاهز للإطلاق 🚀',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          shadows: [Shadow(color: Colors.black, blurRadius: 12)],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          if (t < 0.68) {
            final flyT = ((t - 0.42) / 0.26).clamp(0.0, 1.0);
            final easeFly = Curves.easeInCubic.transform(flyT);
            final offsetY = (screenH * 0.45) * (1.0 - easeFly);
            final rocketSize = screenW * 0.55;

            return SizedBox(
              width: screenW,
              height: screenH,
              child: Center(
                child: Transform.translate(
                  offset: Offset(0, offsetY),
                  child: SizedBox(
                    width: rocketSize,
                    height: rocketSize,
                    child: cachedGiftArt,
                  ),
                ),
              ),
            );
          }

          final boomT = ((t - 0.68) / 0.32).clamp(0.0, 1.0);
          if (_lastHapticStep != 99) {
            _lastHapticStep = 99;
            HapticFeedback.heavyImpact();
          }

          return SizedBox(
            width: screenW,
            height: screenH,
            child: CustomPaint(
              painter: _CinematicGiftVfxPainter(
                progress: boomT,
                isRocket: true,
              ),
            ),
          );
        }

        final appear = (t / .10).clamp(0.0, 1.0);
        final disappear = ((1 - t) / .10).clamp(0.0, 1.0);
        final alpha = math.min(appear, disappear);
        final topOffset = MediaQuery.paddingOf(context).top + 56.0;

        return Opacity(
          opacity: alpha,
          child: SizedBox(
            width: screenW,
            height: screenH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: topOffset,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: cachedGiftArt!,
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _CinematicGiftVfxPainter(
                      progress: t,
                      isRocket: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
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
        isRocket ? const Color(0xFFFF6D00) : const Color(0xFFFFD54A);
    final secondary =
        isRocket ? const Color(0xFFFFD54A) : const Color(0xFFFF80AB);

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primary.withOpacity(0.45 * (1 - progress * 0.4)),
          secondary.withOpacity(0.22 * (1 - progress * 0.5)),
          Colors.transparent,
        ],
        stops: const [0.05, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: maxR));
    canvas.drawCircle(center, maxR * 0.85, glowPaint);

    final rayPaint = Paint()
      ..color = const Color(0xFFFFF59D).withOpacity(0.16)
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

    if (isRocket && progress > 0.10 && progress < 0.75) {
      final flashT = ((progress - 0.10) / 0.65).clamp(0.0, 1.0);
      final flashAlpha = math.sin(flashT * math.pi) * 0.85;
      final flashPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withOpacity(flashAlpha),
            const Color(0xFFFF9100).withOpacity(flashAlpha * 0.75),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: maxR * 0.95));
      canvas.drawCircle(center, maxR * 0.95, flashPaint);
    }

    const sparkCount = 36;
    for (int i = 0; i < sparkCount; i++) {
      final seed = (i * 1.6180339) % 1.0;
      final angle = (i * (2 * math.pi / sparkCount)) + seed * 0.5;
      final burstT = ((progress - 0.05) / 0.95).clamp(0.0, 1.0);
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

      final tailDist = math.max(0.0, dist - 14.0 * (1 - burstT * 0.5));
      final tx = center.dx + math.cos(angle) * tailDist;
      final ty = center.dy + math.sin(angle) * tailDist + gravity;
      canvas.drawLine(Offset(tx, ty), Offset(px, py), sparkPaint);
      canvas.drawCircle(Offset(px, py), 2.4 * (1 - burstT * 0.4), sparkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CinematicGiftVfxPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
