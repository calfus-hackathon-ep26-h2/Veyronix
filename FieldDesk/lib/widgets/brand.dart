import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/theme.dart';

/// App icon: rounded ink tile with the orange [•] mark.
class HmsLogo extends StatelessWidget {
  const HmsLogo({super.key, this.size = 40, this.onDark = false});
  final double size;

  /// On dark surfaces the tile flips to paper so it stays visible.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: onDark ? Hms.paper : Hms.ink,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      child: CustomPaint(
        painter: _MarkPainter(dot: onDark ? Hms.ink : Hms.paper),
      ),
    );
  }
}

/// The bare [•] mark, no tile.
class BracketMark extends StatelessWidget {
  const BracketMark({super.key, this.size = 28, this.dot = Hms.paper});
  final double size;
  final Color dot;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _MarkPainter(dot: dot, inset: 0.08)),
      );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({required this.dot, this.inset = 0.24});
  final Color dot;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = Hms.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * (inset < 0.2 ? 0.12 : 0.09)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final top = h * (inset + 0.02);
    final bottom = h * (1 - inset - 0.02);
    final l = w * inset;
    final r = w * (1 - inset);
    final arm = w * 0.12;

    final left = Path()
      ..moveTo(l + arm, top)
      ..lineTo(l, top)
      ..lineTo(l, bottom)
      ..lineTo(l + arm, bottom);
    final right = Path()
      ..moveTo(r - arm, top)
      ..lineTo(r, top)
      ..lineTo(r, bottom)
      ..lineTo(r - arm, bottom);

    canvas.drawPath(left, stroke);
    canvas.drawPath(right, stroke);
    canvas.drawCircle(Offset(w / 2, h / 2), w * 0.085, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) =>
      old.dot != dot || old.inset != inset;
}

/// HoldMyScope wordmark — "My" in orange.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22, this.onDark = false});
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: T.display(size, color: onDark ? Hms.paper : Hms.ink),
        children: [
          const TextSpan(text: 'Hold'),
          TextSpan(
            text: 'My',
            style: TextStyle(color: onDark ? Hms.orange : Hms.ember),
          ),
          const TextSpan(text: 'Scope'),
        ],
      ),
    );
  }
}
