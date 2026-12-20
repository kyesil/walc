import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:walc/core/model.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/iso_shapes.dart';

/// Contact sheet for visual review: set `ISO_SHEET=<dir>` to write PNGs.
Future<void> _sheet(String dir, Brightness b, double cell) async {
  final cs = buildTheme(b).colorScheme;
  final pal = IsoPalette.of(cs);
  final specs = isoCatalog();
  const cols = 10;
  final rows = (specs.length / cols).ceil();
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, cols * cell, rows * cell), Paint()..color = cs.surfaceContainerLow);
  for (final (i, s) in specs.indexed) {
    final r = Rect.fromLTWH((i % cols) * cell, (i ~/ cols) * cell, cell, cell);
    IsoShape.paint(c, r, s, pal);
  }
  final img = await rec.endRecording().toImage((cols * cell).round(), (rows * cell).round());
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  File('$dir/iso_${b.name}_${cell.round()}.png').writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('A-ISO-1 her şekil 24 ve 160 px, iki temada hatasız çizilir', (tester) async {
    for (final b in Brightness.values) {
      final pal = IsoPalette.of(buildTheme(b).colorScheme);
      for (final s in isoCatalog()) {
        for (final size in [24.0, 160.0]) {
          final rec = ui.PictureRecorder();
          IsoShape.paint(Canvas(rec), Rect.fromLTWH(0, 0, size, size), s, pal);
          rec.endRecording().dispose();
        }
        // line drawing orientations: 6 axes + 45° cases
        for (final d in const [
          Vec3(1, 0, 0), Vec3(-1, 0, 0), Vec3(0, 1, 0), Vec3(0, -1, 0),
          Vec3(0, 0, 1), Vec3(0, 0, -1), Vec3(0.7071, 0.7071, 0), Vec3(0.7071, 0, 0.7071),
        ]) {
          final rec = ui.PictureRecorder();
          IsoShape.paintAt(Canvas(rec), const Offset(50, 50), d, 9, s, pal);
          rec.endRecording().dispose();
        }
        expect(isoHalfLength(s), greaterThan(0), reason: s.key);
      }
    }
    final dir = Platform.environment['ISO_SHEET'];
    if (dir != null) {
      await tester.runAsync(() async {
        for (final b in Brightness.values) {
          await _sheet(dir, b, 160);
        }
        await _sheet(dir, Brightness.light, 32);
      });
    }
  });

  testWidgets('A-ISO-2 IsoGlyph widget iki temada', (tester) async {
    for (final b in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(b),
        home: Scaffold(
          body: Wrap(children: [
            IsoGlyph.fit('gate', size: 24),
            IsoGlyph.fit('chk_swing', size: 64),
            IsoGlyph(const IsoSpec('elbow'), size: 120, semanticLabel: 'elbow'),
          ]),
        ),
      ));
      expect(find.byType(IsoGlyph), findsNWidgets(3));
    }
  });
}
