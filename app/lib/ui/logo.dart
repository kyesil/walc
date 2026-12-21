import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import 'logo_data.dart';

/// Uygulama içi logo: yalnız borudan W işareti (tam logo "Walculator" yalnız tanıtım
/// sitesinde). Çizim verisini scripts/icons.py üretir.
class WalcLogo extends StatelessWidget {
  const WalcLogo({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: appName,
      image: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: CustomPaint(
          size: Size(height * logoMarkWidth / logoHeight, height),
          painter: _LogoPainter(
            dark ? const Color(0xFFF8FAFC) : const Color(0xFF1E3A5F),
            dark ? const Color(0xFF4DB1F5) : const Color(0xFF2F8FE3),
          ),
        ),
      ),
    );
  }
}

/// Yalnız M, L, C, Z ve mutlak koordinat okur.
Path _path(String d) {
  final p = Path();
  for (final m in RegExp(r'([MLCZ])([^MLCZ]*)').allMatches(d)) {
    final n = [for (final v in m[2]!.trim().split(RegExp(r'\s+'))) if (v.isNotEmpty) double.parse(v)];
    switch (m[1]) {
      case 'M':
        p.moveTo(n[0], n[1]);
      case 'L':
        p.lineTo(n[0], n[1]);
      case 'C':
        for (var i = 0; i < n.length; i += 6) {
          p.cubicTo(n[i], n[i + 1], n[i + 2], n[i + 3], n[i + 4], n[i + 5]);
        }
      case 'Z':
        p.close();
    }
  }
  return p;
}

final _strokes = [for (final (flow, w, round, d) in logoStrokes) (flow, w, round, _path(d))];

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.body, this.flow);
  final Color body, flow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / logoHeight);
    for (final (isFlow, w, round, path) in _strokes) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
          ..strokeJoin = StrokeJoin.round
          ..color = isFlow ? flow : body,
      );
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.body != body || old.flow != flow;
}
