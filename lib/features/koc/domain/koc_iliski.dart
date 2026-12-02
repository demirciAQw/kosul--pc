/// Günlük ilişkiler (saf Dart): çalışma süresi, ruh hali, uyku. Korelasyon NEDENSELLİK
/// göstermez; metin bunu açıkça söyler. n < [enAz] ise hesaplanmaz.
library;

import 'dart:math' as math;

import 'koc_veri.dart';

const iliskiEnAz = 21;
const iliskiNedensellik = 'Not: ilişki nedensellik değildir; üçüncü bir etken ya da tesadüf olabilir.';

/// Pearson korelasyonu; en az 2 çift ve iki dizide de değişim gerekir, yoksa null.
double? pearson(List<double> x, List<double> y) {
  final n = x.length;
  if (n != y.length || n < 2) return null;
  final mx = x.reduce((a, b) => a + b) / n;
  final my = y.reduce((a, b) => a + b) / n;
  var sxy = 0.0, sxx = 0.0, syy = 0.0;
  for (var i = 0; i < n; i++) {
    final dx = x[i] - mx, dy = y[i] - my;
    sxy += dx * dy;
    sxx += dx * dx;
    syy += dy * dy;
  }
  if (sxx == 0 || syy == 0) return null;
  return sxy / math.sqrt(sxx * syy);
}

/// Sıra değerleri (eşitlerde ortalama sıra).
List<double> siralar(List<double> v) {
  final idx = List.generate(v.length, (i) => i)..sort((a, b) => v[a].compareTo(v[b]));
  final r = List<double>.filled(v.length, 0);
  var i = 0;
  while (i < idx.length) {
    var j = i;
    while (j + 1 < idx.length && v[idx[j + 1]] == v[idx[i]]) {
      j++;
    }
    final ort = (i + j) / 2 + 1;
    for (var k = i; k <= j; k++) {
      r[idx[k]] = ort;
    }
    i = j + 1;
  }
  return r;
}

/// Spearman sıra korelasyonu (sıralar üzerinde Pearson).
double? spearman(List<double> x, List<double> y) {
  if (x.length != y.length || x.length < 2) return null;
  return pearson(siralar(x), siralar(y));
}

/// "var" = |rho| >= 0,3 ve |rho| > 2/√n.
bool iliskiVar(double rho, int n) => rho.abs() >= 0.3 && rho.abs() > 2 / math.sqrt(n);

String _satir(String ad, List<double> x, List<double> y, int enAz) {
  final n = x.length;
  if (n < enAz) return '- $ad: hesaplanmadı (n=$n, eşik $enAz)';
  final rho = spearman(x, y);
  if (rho == null) return '- $ad: hesaplanmadı (n=$n, değerlerden biri hiç değişmiyor)';
  final r = rho.toStringAsFixed(2).replaceAll('.', ',');
  return '- $ad: rho=$r (n=$n), ${iliskiVar(rho, n) ? 'ilişki var' : 'belirgin ilişki yok'}';
}

String kocIliski(KocVeri v, {int gun = 60, int enAz = iliskiEnAz}) {
  final bas = gunBasi(v.simdi.subtract(Duration(days: gun)));
  final calisma = <String, int>{};
  for (final o in v.oturumlar) {
    if (o.basla.isBefore(bas)) continue;
    calisma[gunAnahtari(o.basla)] = (calisma[gunAnahtari(o.basla)] ?? 0) + o.dakika;
  }
  final mood = <String, List<int>>{};
  for (final a in v.anlikNotlar) {
    if (a.mood == null || a.tarih.isBefore(bas)) continue;
    mood.putIfAbsent(gunAnahtari(a.tarih), () => []).add(a.mood!);
  }
  double ortMood(String g) => mood[g]!.reduce((a, b) => a + b) / mood[g]!.length;

  final satirlar = <String>[];
  {
    final x = <double>[], y = <double>[];
    for (final g in mood.keys) {
      x.add((calisma[g] ?? 0).toDouble());
      y.add(ortMood(g));
    }
    satirlar.add(_satir('çalışma süresi ↔ ruh hali (aynı gün)', x, y, enAz));
  }
  final uyku = v.uyku;
  if (uyku != null) {
    final u = {for (final g in uyku) if (!g.gun.isBefore(bas)) gunAnahtari(g.gun): g.dakika};
    final x1 = <double>[], y1 = <double>[], x2 = <double>[], y2 = <double>[];
    for (final e in u.entries) {
      if (mood.containsKey(e.key)) {
        x1.add(e.value.toDouble());
        y1.add(ortMood(e.key));
      }
      final d = DateTime.parse(e.key);
      final sonraki = gunAnahtari(DateTime(d.year, d.month, d.day + 1));
      x2.add(e.value.toDouble());
      y2.add((calisma[sonraki] ?? 0).toDouble());
    }
    satirlar.add(_satir('uyku süresi ↔ ruh hali (aynı gün)', x1, y1, enAz));
    satirlar.add(_satir('uyku süresi ↔ ertesi gün çalışma', x2, y2, enAz));
  }
  return 'İLİŞKİLER (son $gun gün, Spearman):\n${satirlar.join('\n')}\n$iliskiNedensellik';
}
