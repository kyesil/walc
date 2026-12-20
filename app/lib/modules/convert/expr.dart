/// Küçük hesap makinesi ifadesi çözücü (saf Dart): `3*25.4`, `(10+2)/4`, `2^3`, `-1,5e3`.
///
/// Desteklenen: + − * / ^ (sağdan birleşir), parantez, tekli ±, ondalık ayırıcı `.` veya `,`,
/// bilimsel gösterim, `×` ve `÷` karakterleri, `pi`. Binlik ayırıcı desteklenmez.
/// Hatalı ifadede null döner.
library;

import 'dart:math' as math;

double? evalExpr(String input) {
  final s = input
      .replaceAll(' ', '')
      .replaceAll('×', '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-')
      .replaceAll(',', '.')
      .toLowerCase();
  if (s.isEmpty) return null;
  final p = _Parser(s);
  try {
    final v = p.expr();
    if (p.i != s.length) return null;
    return v.isNaN ? null : v;
  } on FormatException {
    return null;
  }
}

class _Parser {
  final String s;
  int i = 0;
  _Parser(this.s);

  String? get _c => i < s.length ? s[i] : null;

  double expr() {
    var v = term();
    while (_c == '+' || _c == '-') {
      final op = s[i++];
      final r = term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double term() {
    var v = unary();
    while (_c == '*' || _c == '/') {
      final op = s[i++];
      final r = unary();
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  double unary() {
    if (_c == '-') {
      i++;
      return -unary();
    }
    if (_c == '+') {
      i++;
      return unary();
    }
    return power();
  }

  double power() {
    final b = atom();
    if (_c == '^') {
      i++;
      final e = unary(); // sağdan birleşir: 2^3^2 = 2^9
      return math.pow(b, e).toDouble();
    }
    return b;
  }

  double atom() {
    if (_c == '(') {
      i++;
      final v = expr();
      if (_c != ')') throw const FormatException('missing )');
      i++;
      return v;
    }
    if (s.startsWith('pi', i)) {
      i += 2;
      return math.pi;
    }
    final m = RegExp(r'(\d+\.?\d*|\.\d+)(e[+-]?\d+)?').matchAsPrefix(s, i);
    if (m == null) throw const FormatException('number expected');
    i = m.end;
    return double.parse(m.group(0)!);
  }
}
