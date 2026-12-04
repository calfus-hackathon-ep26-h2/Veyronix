import 'package:flutter/material.dart';

void main() => runApp(const FieldDeskApp());

/// Brand colours.
class Palette {
  Palette._();
  static const ink = Color(0xFF0F1B2D);
  static const paper = Color(0xFFF6F4EE);
  static const orange = Color(0xFFFF6B2C);
  static const mist = Color(0xFF94A3B8);
}

class FieldDeskApp extends StatelessWidget {
  const FieldDeskApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FieldDesk',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Palette.orange),
        scaffoldBackgroundColor: Palette.ink,
        useMaterial3: true,
      ),
      home: const HoldOnScreen(),
    );
  }
}

class HoldOnScreen extends StatelessWidget {
  const HoldOnScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BracketMark(size: 96),
            const SizedBox(height: 28),
            Text(
              'Hold on.',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: Palette.paper,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Something is coming.',
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: Palette.mist),
            ),
          ],
        ),
      ),
    );
  }
}

/// The [ • ] mark: two orange brackets around a dot.
class BracketMark extends StatelessWidget {
  const BracketMark({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _BracketPainter()),
      );
}

class _BracketPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, arm = w * 0.14;
    final stroke = Paint()
      ..color = Palette.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final top = h * 0.12, bottom = h * 0.88, l = w * 0.1, r = w * 0.9;
    canvas.drawPath(
        Path()
          ..moveTo(l + arm, top)
          ..lineTo(l, top)
          ..lineTo(l, bottom)
          ..lineTo(l + arm, bottom),
        stroke);
    canvas.drawPath(
        Path()
          ..moveTo(r - arm, top)
          ..lineTo(r, top)
          ..lineTo(r, bottom)
          ..lineTo(r - arm, bottom),
        stroke);
    canvas.drawCircle(
        Offset(w / 2, h / 2), w * 0.09, Paint()..color = Palette.paper);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
