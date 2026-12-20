import 'package:flutter_test/flutter_test.dart';
import 'package:walc/core/hydraulics.dart';
import 'package:walc/core/model.dart';
import 'package:walc/ui/common.dart';
import 'package:walc/ui/report_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDF raporu Türkçe karakterlerle üretilir', () async {
    final p = Project(name: 'Şantiye güçlendirme hattı', flow: 35, notes: 'Çığ, şöğüı')
      ..els = [
        El('fit', fit: 'entrance'),
        El('pipe', len: 8),
        El('elbow', angle: 90, kind: 'lr', to: '+z'),
        El('pipe', len: 14),
        El('fit', fit: 'chk_swing', variant: 'Wafer', pn: 'PN16'),
        El('fit', fit: 'gate', variant: 'F4 · EN 558-14', pn: 'PN16'),
        El('reducer', spec: PipeSpec('hdpe_sdr11', 'Ø63')),
        El('tee', kind: 'branch', to: '+y'),
        El('pipe', len: 40),
        El('custom', name: 'Eşanjör', dh: 3),
        El('fit', fit: 'exit'),
      ];
    for (final tr in [true, false]) {
      final bytes = await buildPdf(T(tr), p, calculate(p), null);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(20000)); // gömülü font dahil
    }
  });
}
