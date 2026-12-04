import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/colors.dart';
import '../theme/theme.dart';
import 'home_shell.dart';

/// Deep space behind the ink, used only on the opening sequence.
const _void = Color(0xFF060B14);

/// Opening sequence: a perspective grid boots up, the [•] mark traces
/// itself in light, the dot ignites, the wordmark decodes, then the app
/// is revealed through an expanding ring. Tap anywhere to skip.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.next = const HomeShell()});
  final Widget next;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4400),
  );
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  final List<_Particle> _particles = _Particle.field(70);
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _intro.addStatusListener((s) {
      if (s == AnimationStatus.completed) _leave();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.of(context).disableAnimations) {
        _intro.duration = const Duration(milliseconds: 1200);
      }
      _intro.forward();
    });
  }

  void _leave() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(_RevealRoute(widget.next));
  }

  @override
  void dispose() {
    _intro.dispose();
    _ambient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _leave,
      child: Scaffold(
        backgroundColor: _void,
        body: AnimatedBuilder(
          animation: Listenable.merge([_intro, _ambient]),
          builder: (context, _) {
            final t = _intro.value;
            final a = _ambient.value;
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _BackdropPainter(t, a, _particles)),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 168,
                        height: 168,
                        child: CustomPaint(painter: _CorePainter(t, a)),
                      ),
                      const SizedBox(height: 34),
                      _DecodedWordmark(t: t, a: a),
                      const SizedBox(height: 14),
                      _Tagline(t: t, a: a),
                    ],
                  ),
                ),
                SafeArea(child: _Hud(t: t, a: a)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Maps [t] into the window [from, to] and eases it.
double _iv(double t, double from, double to, [Curve curve = Curves.linear]) =>
    curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

TextStyle _mono(double size, Color color, {FontWeight? weight}) =>
    GoogleFonts.jetBrainsMono(
      fontSize: size,
      color: color,
      fontWeight: weight ?? FontWeight.w500,
      letterSpacing: 1.2,
    );

// ─── Backdrop: grid floor, particles, scan sweep, corner brackets ─────────

class _Particle {
  _Particle(this.x, this.y, this.speed, this.size, this.phase, this.warm);
  final double x, y, speed, size, phase;
  final bool warm;

  static List<_Particle> field(int n) {
    final r = math.Random(7);
    return List.generate(
      n,
      (_) => _Particle(
        r.nextDouble(),
        r.nextDouble(),
        0.4 + r.nextDouble() * 1.6,
        0.6 + r.nextDouble() * 1.6,
        r.nextDouble(),
        r.nextDouble() < 0.35,
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t, this.a, this.particles);
  final double t, a;
  final List<_Particle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    final on = _iv(t, 0, 0.25, Curves.easeOut);

    // Ink glow at the centre fading into deep space.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.15),
          radius: 0.9,
          colors: [Color.lerp(_void, Hms.ink3, on)!, Hms.ink, _void],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );

    // Perspective grid floor, rolling toward the viewer.
    final horizon = h * 0.66;
    final vp = Offset(w / 2, horizon);
    final floor = Rect.fromLTRB(0, horizon, w, h);

    canvas.drawRect(
      Rect.fromCenter(center: vp, width: w * 1.4, height: h * 0.22),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Hms.orange.withValues(alpha: 0.22 * on),
            Hms.orange.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCenter(center: vp, width: w * 1.4, height: h * 0.22),
        ),
    );

    final vertical = Paint()
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Hms.orange.withValues(alpha: 0),
          Hms.orange.withValues(alpha: 0.38 * on),
        ],
      ).createShader(floor);
    const cols = 18;
    for (var i = -cols; i <= cols; i++) {
      canvas.drawLine(vp, Offset(w / 2 + i * (w / cols) * 1.5, h), vertical);
    }

    final horizontal = Paint()..strokeWidth = 1;
    const rows = 14;
    final roll = (a * 10) % 1.0;
    for (var i = 0; i < rows; i++) {
      final z = (i + roll) / rows;
      final y = horizon + (h - horizon) * z * z;
      horizontal.color = Hms.orange.withValues(alpha: 0.5 * z * on);
      canvas.drawLine(Offset(0, y), Offset(w, y), horizontal);
    }
    canvas.drawLine(
      Offset(0, horizon),
      Offset(w, horizon),
      Paint()
        ..strokeWidth = 1.2
        ..color = Hms.orange.withValues(alpha: 0.55 * on),
    );

    // Drifting particles.
    final dot = Paint();
    for (final p in particles) {
      final y = (p.y - a * p.speed * 0.25) % 1.0;
      final twinkle =
          0.35 + 0.65 * (0.5 + 0.5 * math.sin(2 * math.pi * (a * 4 + p.phase)));
      dot.color = (p.warm ? Hms.orange : Hms.fog)
          .withValues(alpha: 0.55 * twinkle * on);
      canvas.drawCircle(Offset(p.x * w, y * horizon), p.size, dot);
    }

    // One scan sweep from top to bottom while the system boots.
    final s = _iv(t, 0.02, 0.38, Curves.easeInOut);
    if (s > 0 && s < 1) {
      final y = s * h;
      final band = Rect.fromLTRB(0, y - 140, w, y);
      canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Hms.orange.withValues(alpha: 0),
              Hms.orange.withValues(alpha: 0.16),
            ],
          ).createShader(band),
      );
      canvas.drawLine(
        Offset(0, y),
        Offset(w, y),
        Paint()
          ..strokeWidth = 1.5
          ..color = Hms.orange.withValues(alpha: 0.9),
      );
    }

    // Screen corner brackets echo the [•] mark.
    final c = _iv(t, 0.08, 0.32, Curves.easeOutCubic);
    if (c > 0) {
      final m = 18.0, arm = 30.0 * c;
      final hud = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.square
        ..color = Hms.mist.withValues(alpha: 0.55 * c);
      for (final corner in [
        (Offset(m, m), 1.0, 1.0),
        (Offset(w - m, m), -1.0, 1.0),
        (Offset(m, h - m), 1.0, -1.0),
        (Offset(w - m, h - m), -1.0, -1.0),
      ]) {
        final (o, dx, dy) = corner;
        canvas.drawPath(
          Path()
            ..moveTo(o.dx + dx * arm, o.dy)
            ..lineTo(o.dx, o.dy)
            ..lineTo(o.dx, o.dy + dy * arm),
          hud,
        );
      }
    }

    // Vignette.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 1.1,
          colors: [Colors.transparent, _void.withValues(alpha: 0.85)],
          stops: const [0.6, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) =>
      old.t != t || old.a != a;
}

// ─── Core: HUD rings, traced [•] mark, ignition, shockwaves ───────────────

class _CorePainter extends CustomPainter {
  _CorePainter(this.t, this.a);
  final double t, a;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final spin = a * 2 * math.pi;

    // Halo behind the mark once the dot ignites.
    final ignite = _iv(t, 0.40, 0.56, Curves.elasticOut);
    final glowOn = _iv(t, 0.40, 0.50);
    final pulse = 1 + 0.08 * math.sin(a * 2 * math.pi * 6);
    if (glowOn > 0) {
      final r = 120.0 * pulse;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Hms.orange.withValues(alpha: 0.35 * glowOn),
              Hms.orange.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // Outer rotating HUD ring: three arcs.
    final ringIn = _iv(t, 0.14, 0.36, Curves.easeOutCubic);
    if (ringIn > 0) {
      final outer = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = Hms.orange.withValues(alpha: 0.75 * ringIn);
      final r = 82.0 * (0.7 + 0.3 * ringIn);
      for (var k = 0; k < 3; k++) {
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: r),
          spin + k * 2 * math.pi / 3,
          math.pi / 3 * ringIn,
          false,
          outer,
        );
      }

      // Inner counter-rotating tick ring.
      final tick = Paint()
        ..strokeWidth = 1.4
        ..color = Hms.fog.withValues(alpha: 0.45 * ringIn);
      const ticks = 36;
      for (var k = 0; k < ticks; k++) {
        final ang = -spin * 1.5 + k * 2 * math.pi / ticks;
        final long = k % 9 == 0;
        final r1 = 68.0, r2 = long ? 60.0 : 64.0;
        canvas.drawLine(
          c + Offset(math.cos(ang), math.sin(ang)) * r1,
          c + Offset(math.cos(ang), math.sin(ang)) * r2,
          tick,
        );
      }
    }

    // The [•] mark traces itself in light.
    final trace = _iv(t, 0.12, 0.44, Curves.easeInOutCubic);
    if (trace > 0) {
      const s = 96.0;
      final o = c - const Offset(s / 2, s / 2);
      const inset = 0.08;
      final top = s * (inset + 0.02), bottom = s * (1 - inset - 0.02);
      const l = s * inset, r = s * (1 - inset), arm = s * 0.12;
      final paths = [
        Path()
          ..moveTo(l + arm, top)
          ..lineTo(l, top)
          ..lineTo(l, bottom)
          ..lineTo(l + arm, bottom),
        Path()
          ..moveTo(r - arm, top)
          ..lineTo(r, top)
          ..lineTo(r, bottom)
          ..lineTo(r - arm, bottom),
      ];

      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Hms.orange.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      final crisp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Hms.orange;
      final spark = Paint()..color = Colors.white;

      for (final p in paths) {
        for (final m in p.shift(o).computeMetrics()) {
          final len = m.length * trace;
          final seg = m.extractPath(0, len);
          canvas.drawPath(seg, glow);
          canvas.drawPath(seg, crisp);
          if (trace < 1) {
            final tip = m.getTangentForOffset(len)?.position;
            if (tip != null) {
              canvas.drawCircle(
                tip,
                7,
                Paint()
                  ..color = Hms.orange
                  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
              );
              canvas.drawCircle(tip, 2.6, spark);
            }
          }
        }
      }
    }

    // Dot ignites.
    if (ignite > 0) {
      final r = 96 * 0.085 * ignite;
      canvas.drawCircle(
        c,
        r * 2.4 * pulse,
        Paint()
          ..color = Hms.orange.withValues(alpha: 0.8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
      canvas.drawCircle(c, r, Paint()..color = Hms.paper);
    }

    // Shockwaves from the ignition.
    for (var k = 0; k < 3; k++) {
      final p = _iv(t, 0.42 + k * 0.07, 0.78 + k * 0.07, Curves.easeOutCubic);
      if (p <= 0 || p >= 1) continue;
      canvas.drawCircle(
        c,
        12 + p * 190,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * (1 - p)
          ..color = Hms.orange.withValues(alpha: 0.7 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CorePainter old) => old.t != t || old.a != a;
}

// ─── Wordmark that decodes from noise ─────────────────────────────────────

class _DecodedWordmark extends StatelessWidget {
  const _DecodedWordmark({required this.t, required this.a});
  final double t, a;

  static const _word = 'HoldMyScope';
  static const _noise = r'#%&*<>/\[]{}=+01ABXZ$@';

  @override
  Widget build(BuildContext context) {
    const start = 0.44, step = 0.024, scramble = 0.07;
    final tick = (a * 8000 / 45).floor();
    final settled = _iv(t, start + _word.length * step + scramble, 0.80);

    final spans = <TextSpan>[];
    for (var i = 0; i < _word.length; i++) {
      final reveal = start + i * step;
      final orange = i == 4 || i == 5; // "My"
      final finalColor = orange ? Hms.orange : Hms.paper;

      if (t < reveal) {
        spans.add(TextSpan(
          text: _word[i],
          style: const TextStyle(color: Colors.transparent),
        ));
      } else if (t < reveal + scramble) {
        final g = _noise[math.Random(tick * 31 + i).nextInt(_noise.length)];
        spans.add(TextSpan(
          text: g,
          style: TextStyle(color: Hms.orange.withValues(alpha: 0.85)),
        ));
      } else {
        spans.add(TextSpan(
          text: _word[i],
          style: TextStyle(color: finalColor),
        ));
      }
    }

    return Text.rich(
      TextSpan(
        style: T.display(42, color: Hms.paper).copyWith(
          letterSpacing: 1.5 - 2.2 * settled,
          shadows: [
            Shadow(
              color: Hms.orange.withValues(alpha: 0.45 * settled),
              blurRadius: 22,
            ),
          ],
        ),
        children: spans,
      ),
    );
  }
}

class _Tagline extends StatelessWidget {
  const _Tagline({required this.t, required this.a});
  final double t, a;

  static const _text = 'EVERY PROMISE · EVERY PENNY · EVERY PROOF';

  @override
  Widget build(BuildContext context) {
    final typed = (_iv(t, 0.62, 0.84) * _text.length).round();
    final blink = (a * 8 * 2).floor().isEven;
    final cursorOn = t > 0.6 && (typed < _text.length || blink);
    return Text.rich(
      TextSpan(
        style: _mono(11, Hms.fog),
        children: [
          TextSpan(text: _text.substring(0, typed)),
          TextSpan(
            text: '▌',
            style: TextStyle(
              color: cursorOn ? Hms.orange : Colors.transparent,
            ),
          ),
          TextSpan(
            text: _text.substring(typed),
            style: const TextStyle(color: Colors.transparent),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

// ─── HUD: system labels, boot log, progress ───────────────────────────────

class _Hud extends StatelessWidget {
  const _Hud({required this.t, required this.a});
  final double t, a;

  static const _log = [
    (0.14, 'BOOT', 'scope engine'),
    (0.32, 'SYNC', 'contracts · holds · money'),
    (0.50, 'HASH', 'proof ledger'),
    (0.68, 'LINK', 'reminders'),
    (0.86, 'READY', 'all systems nominal'),
  ];

  @override
  Widget build(BuildContext context) {
    final on = _iv(t, 0.05, 0.25);
    final progress = _iv(t, 0.12, 0.92, Curves.easeInOut);
    final skipBlink = 0.5 + 0.5 * math.sin(a * 2 * math.pi * 3);

    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 28, 34, 30),
      child: Opacity(
        opacity: on,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('HMS//OS', style: _mono(10, Hms.orange)),
                const SizedBox(width: 8),
                Text('v0.1', style: _mono(10, Hms.mist)),
                const Spacer(),
                Text(
                  'TAP TO SKIP',
                  style: _mono(
                    10,
                    Hms.mist.withValues(alpha: 0.4 + 0.5 * skipBlink),
                  ),
                ),
              ],
            ),
            const Spacer(),
            for (var i = 0; i < _log.length; i++)
              if (t >= _log[i].$1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _LogLine(
                    tag: _log[i].$2,
                    text: _log[i].$3,
                    done: i == _log.length - 1 ||
                        (i + 1 < _log.length && t >= _log[i + 1].$1),
                  ),
                ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _ProgressBar(progress)),
                const SizedBox(width: 12),
                Text(
                  '${(progress * 100).round().toString().padLeft(3, '0')}%',
                  style: _mono(10, Hms.fog),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({required this.tag, required this.text, required this.done});
  final String tag, text;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: _mono(10, Hms.mist),
        children: [
          TextSpan(text: '> ${tag.padRight(6)}'),
          TextSpan(text: text, style: const TextStyle(color: Hms.fog)),
          TextSpan(
            text: done ? '  [OK]' : '  ...',
            style: TextStyle(color: done ? Hms.orange : Hms.mist),
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar(this.value);
  final double value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 3,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Container(color: Hms.ink3),
            Container(
              width: box.maxWidth * value,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Hms.ember, Hms.orange],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Hms.orange.withValues(alpha: 0.8),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Exit: the app is revealed through an expanding ring ──────────────────

class _RevealRoute extends PageRouteBuilder<void> {
  _RevealRoute(Widget page)
      : super(
          transitionDuration: const Duration(milliseconds: 900),
          pageBuilder: (_, __, ___) => page,
          transitionsBuilder: (context, animation, _, child) {
            final v = Curves.easeInOutCubic.transform(animation.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                ClipPath(clipper: _CircleClipper(v), child: child),
                IgnorePointer(child: CustomPaint(painter: _RingEdge(v))),
              ],
            );
          },
        );
}

double _revealRadius(Size s, double v) =>
    v * math.sqrt(s.width * s.width + s.height * s.height) / 2;

class _CircleClipper extends CustomClipper<Path> {
  _CircleClipper(this.v);
  final double v;

  @override
  Path getClip(Size size) => Path()
    ..addOval(Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: _revealRadius(size, v),
    ));

  @override
  bool shouldReclip(covariant _CircleClipper old) => old.v != v;
}

class _RingEdge extends CustomPainter {
  _RingEdge(this.v);
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    if (v <= 0 || v >= 1) return;
    final c = size.center(Offset.zero);
    final r = _revealRadius(size, v);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = Hms.orange.withValues(alpha: 0.6 * (1 - v))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Hms.orange.withValues(alpha: 1 - v),
    );
  }

  @override
  bool shouldRepaint(covariant _RingEdge old) => old.v != v;
}
