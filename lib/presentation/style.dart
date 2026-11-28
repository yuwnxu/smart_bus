import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

const blue = Color(0xff0089ed);
const red = Color(0xffff514b);
const yellow = Color(0xffffbd19);
const muted = Color(0xff85858a);
const pale = Color(0xfff0eff3);
const rule = Color(0xffe2e2e5);
const ink = Color(0xff111111);
const purple = Color(0xff9466b6);

// Layout measurements are expressed in logical pixels at a reference width of 393.
double scaleOf(BuildContext context) => (MediaQuery.sizeOf(context).width / 393).clamp(0.78, 1.20).toDouble();

class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.color = const Color(0xeaffffff), this.border = true});

  final Widget child;
  final double radius;
  final Color color;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: border ? Border.all(color: const Color(0xffdedee0), width: .65) : null,
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(Colors.white.withValues(alpha: .18), color), color, Color.alphaBlend(Colors.white.withValues(alpha: .10), color)]),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: kIsWeb || color.a >= .999 ? decorated : BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: decorated),
    );
  }
}

class TransitIcon extends StatelessWidget {
  const TransitIcon(this.kind, {super.key, this.color = ink, this.size = 27});

  final String kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _TransitPainter(kind, color)),
  );
}

class _TransitPainter extends CustomPainter {
  _TransitPainter(this.kind, this.color);

  final String kind;
  final Color color;

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 32, size.height / 32);
    final p = Paint()
      ..color = color
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (kind == 'map') {
      for (final pts in <List<Offset>>[
        [const Offset(2, 7), const Offset(10, 3), const Offset(10, 25), const Offset(2, 29)],
        [const Offset(12, 3), const Offset(20, 7), const Offset(20, 29), const Offset(12, 25)],
        [const Offset(22, 7), const Offset(30, 3), const Offset(30, 25), const Offset(22, 29)],
      ]) {
        c.drawPath(Path()..addPolygon(pts, true), p);
      }
    } else if (kind == 'stop') {
      c.drawArc(const Rect.fromLTWH(4, 19, 24, 10), -.6, 4.35, false, stroke);
      c.drawLine(const Offset(16, 9), const Offset(16, 24), stroke);
      c.drawCircle(const Offset(16, 6), 4.6, p);
      c.drawCircle(const Offset(15, 5), 1.3, Paint()..color = Colors.white);
    } else {
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 2, 24, 25), const Radius.circular(5)), p);
      final cut = Paint()..color = Colors.white;
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(7, 5, 18, 12), const Radius.circular(2)), cut);
      c.drawCircle(const Offset(9, 22), 2, cut);
      c.drawCircle(const Offset(23, 22), 2, cut);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13, 21, 6, 2), const Radius.circular(1)), cut);
      for (final x in [4.0, 23.0]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 25, 5, 6), const Radius.circular(1.7)), p);
      }
      for (final x in [1.0, 29.0]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 8, 2, 8), const Radius.circular(1)), p);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _TransitPainter oldDelegate) => oldDelegate.kind != kind || oldDelegate.color != color;
}

class BusPinBadge extends StatelessWidget {
  const BusPinBadge({super.key, required this.number, required this.color, this.size = 30, this.active = false});

  final String number;
  final Color color;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final width = size * 1.02;
    final height = size * 1.16;
    final fontSize = number.length > 2 ? size * 0.34 : size * 0.39;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BusPinPainter(color: color, active: active),
            ),
          ),
          Positioned(
            top: height * 0.33,
            child: Text(
              number,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: fontSize, height: 1, color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _BusPinPainter extends CustomPainter {
  const _BusPinPainter({required this.color, required this.active});

  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.48, h * 0.03)
      ..quadraticBezierTo(w * 0.56, h * 0.08, w * 0.68, h * 0.18)
      ..cubicTo(w * 0.86, h * 0.31, w * 0.92, h * 0.55, w * 0.84, h * 0.72)
      ..cubicTo(w * 0.77, h * 0.89, w * 0.63, h * 0.98, w * 0.50, h * 0.98)
      ..cubicTo(w * 0.33, h * 0.98, w * 0.18, h * 0.86, w * 0.13, h * 0.67)
      ..cubicTo(w * 0.08, h * 0.50, w * 0.12, h * 0.30, w * 0.24, h * 0.19)
      ..close();

    final shadowPath = path.shift(const Offset(0, 1));
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = const Color(0x30000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 2.2 : 1.8
        ..isAntiAlias = true
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _BusPinPainter oldDelegate) => oldDelegate.color != color || oldDelegate.active != active;
}

class StopBadge extends StatelessWidget {
  const StopBadge({super.key, this.size = 29});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .17),
      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xffd4b8e7), Color(0xff9566b6)]),
      border: Border.all(color: const Color(0xffe4d4ed), width: .8),
    ),
    child: CustomPaint(painter: _WhiteBus()),
  );
}

class _WhiteBus extends CustomPainter {
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 32, size.height / 32);
    final p = Paint()..color = Colors.white;
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(6, 3, 20, 24), const Radius.circular(5)), p);
    final holes = Paint()..color = const Color(0xffae88cc);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(8, 8, 16, 10), const Radius.circular(2.5)), holes);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(12, 4.5, 8, 2), const Radius.circular(1)), holes);
    c.drawCircle(const Offset(9.5, 22.5), 1.7, holes);
    c.drawCircle(const Offset(22.5, 22.5), 1.7, holes);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13, 22, 6, 1.8), const Radius.circular(1)), holes);
    for (final x in [7.5, 20.5]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 25, 4, 4.5), const Radius.circular(1.7)), p);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class TransportLogo extends StatelessWidget {
  const TransportLogo({super.key});

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _LogoPainter(), size: Size(212, 238));
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 212, size.height / 238);
    final p = Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xffcaa5dc), Color(0xff9468b6)]).createShader(const Rect.fromLTWH(0, 0, 212, 238));
    c.drawPath(
      Path()
        ..moveTo(76, 208)
        ..lineTo(106, 238)
        ..lineTo(136, 208)
        ..close(),
      p,
    );
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 212, 213), const Radius.circular(34)), p);
    final white = Paint()..color = Colors.white;
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(42, 20, 127, 160), const Radius.circular(25)), white);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(50, 50, 111, 61), const Radius.circular(17)), p);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(82, 28, 46, 11), const Radius.circular(6)), p);
    c.drawCircle(const Offset(60, 149), 10, p);
    c.drawCircle(const Offset(151, 149), 10, p);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(79, 139, 53, 20), const Radius.circular(10)), p);
    for (final x in [53.0, 132.0]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 166, 26, 31), const Radius.circular(13)), white);
    }
    c.drawCircle(const Offset(168, 45), 33, Paint()..color = red);
    final hand = Paint()
      ..color = Colors.white
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    c.drawPath(
      Path()
        ..moveTo(165, 24)
        ..lineTo(165, 48)
        ..lineTo(183, 48),
      hand,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.controller, required this.hint, required this.onChanged});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = scaleOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(25 * s),
      child: ColoredBox(
        color: const Color(0xffededee),
        child: SizedBox(
          height: 45 * s,
          child: Row(
            children: [
              SizedBox(width: 13 * s),
              Icon(Icons.search, size: 24 * s, color: ink),
              SizedBox(width: 8 * s),
              Expanded(
                child: TextField(
                  controller: controller,
                  onChanged: onChanged,
                  style: TextStyle(fontSize: 17 * s, color: ink),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(color: const Color(0xff969699), fontSize: 17 * s),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (controller.text.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    controller.clear();
                    onChanged('');
                  },
                  child: Padding(
                    padding: EdgeInsets.all(9 * s),
                    child: Icon(Icons.cancel, color: muted, size: 18 * s),
                  ),
                )
              else
                SizedBox(width: 12 * s),
            ],
          ),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.onTap, this.color = ink, this.background = pale, this.icon, this.active = false});

  final String label;
  final VoidCallback onTap;
  final Color color, background;
  final IconData? icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final s = scaleOf(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 13 * s, vertical: 7 * s),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(28),
          border: active ? Border.all(color: color, width: 1) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 15 * s, color: color), SizedBox(width: 6 * s)],
            Text(
              label,
              style: TextStyle(fontSize: 13 * s, color: color, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class TinySwitch extends StatelessWidget {
  const TinySwitch({super.key, required this.value, required this.onTap, required this.color});

  final bool value;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = scaleOf(context);
    return Semantics(
      toggled: value,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 54 * s,
          height: 24 * s,
          padding: EdgeInsets.all(2 * s),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(color: value ? color : const Color(0xffc4c4c6), borderRadius: BorderRadius.circular(20)),
          child: Container(
            width: 32 * s,
            height: 20 * s,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
          ),
        ),
      ),
    );
  }
}
