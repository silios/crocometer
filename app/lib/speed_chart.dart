// Speed over the last 10 minutes, drawn the same way as the web page.
import 'package:flutter/material.dart';

class SpeedChart extends StatelessWidget {
  const SpeedChart(
    this.points, {
    super.key,
    this.window = const Duration(minutes: 10),
  });

  /// (when, km/h), oldest first.
  final List<(DateTime, double)> points;
  final Duration window;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 110,
    width: double.infinity,
    child: CustomPaint(
      painter: _Painter(points, window, Theme.of(context).colorScheme.primary),
    ),
  );
}

class _Painter extends CustomPainter {
  _Painter(this.points, this.window, this.color);
  final List<(DateTime, double)> points;
  final Duration window;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (points.length < 2) return;
    final now = DateTime.now();
    final maxV = points
        .map((p) => p.$2)
        .fold<double>(4, (a, b) => b > a ? b : a);
    double x(DateTime t) =>
        size.width -
        now.difference(t).inMilliseconds / window.inMilliseconds * size.width;
    double y(double v) => size.height - 4 - v / maxV * (size.height - 8);

    // Step-shaped line: hold each speed until the next sample.
    final line = Path()..moveTo(x(points.first.$1), y(points.first.$2));
    for (var i = 1; i < points.length; i++) {
      line.lineTo(x(points[i].$1), y(points[i - 1].$2));
      line.lineTo(x(points[i].$1), y(points[i].$2));
    }
    line.lineTo(x(now), y(points.last.$2));
    final fill = Path.from(line)
      ..lineTo(x(now), size.height)
      ..lineTo(x(points.first.$1), size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: .15));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _Painter old) => true;
}
