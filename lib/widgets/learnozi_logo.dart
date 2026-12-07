import 'package:flutter/material.dart';
import '../utils/app_colors.dart';

/// Learnozi brand mark: a lime tile with an ink "L" and an emerald dot.
class LearnoziLogo extends StatelessWidget {
  final double size;
  const LearnoziLogo({super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.lime,
        borderRadius: BorderRadius.circular(size * 0.31),
      ),
      child: CustomPaint(painter: _LogoPainter()),
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 48;
    // Scale the 48-unit mark into the centre 55% of the tile.
    canvas.save();
    canvas.translate(size.width * 0.225, size.height * 0.225);
    canvas.scale(0.55);
    final path = Path()
      ..moveTo(14 * s, 8 * s)
      ..lineTo(14 * s, 34 * s)
      ..lineTo(36 * s, 34 * s);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(34 * s, 14 * s), 5 * s, Paint()..color = AppColors.primary);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
