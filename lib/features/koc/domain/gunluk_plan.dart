/// Günün kısa çalışma planı (saf Dart): konu durumundan telefonda yazılır, Claude'a istek gitmez.
library;

import 'konu_durumu.dart';
import 'konu_sirasi.dart';

bool _yeniIslendi(KonuDurumu k, DateTime an) {
  final t = k.sonIslendi;
  if (t == null || k.hal == KonuHali.toparladi) return false;
  return DateTime.utc(an.year, an.month, an.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays == 0;
}

int _oncelik(KonuDurumu k, DateTime an) => switch (k.hal) {
      KonuHali.hataSuruyor => 0,
      KonuHali.yanlisBirikti => 1,
      _ when _yeniIslendi(k, an) => 2,
      KonuHali.calisilmadi => 3,
      _ => 9,
    };

String _neden(KonuDurumu k, DateTime an) => switch (k.hal) {
      KonuHali.hataSuruyor || KonuHali.yanlisBirikti => '${k.yanlis} yanlış/boş var',
      _ when _yeniIslendi(k, an) => 'bugün işlendi',
      _ => 'işlendi, çalışılmadı',
    };

/// [an] için en çok [enCok] iş; önce ayrı dersler. Söylenecek bir şey yoksa null.
String? gunlukPlanMetni(List<KonuDurumu> durumlar, DateTime an, {int enCok = 3, List<({String ders, String konu})> sirada = const []}) {
  final adaylar = [for (final k in durumlar) if (_oncelik(k, an) < 9) k]..sort((a, b) => _oncelik(a, an).compareTo(_oncelik(b, an)));
  if (adaylar.isEmpty) return null;
  final secilen = <KonuDurumu>[];
  final dersler = <String>{};
  for (final k in adaylar) {
    if (secilen.length < enCok && dersler.add(dersKoku(k.ders))) secilen.add(k);
  }
  for (final k in adaylar) {
    if (secilen.length < enCok && !secilen.contains(k)) secilen.add(k);
  }
  return [
    'Bugün şunlara bak:',
    for (final k in secilen)
      '• ${k.ders} · ${k.konu} (${_neden(k, an)})${k.siradakiTest == null ? '' : ' → ${k.siradakiTest!.kitap}, ${k.siradakiTest!.siradaki}'}',
    if (sirada.isNotEmpty) 'Okulda sırada (tahmin): ${sirada.take(3).map((s) => '${s.ders}: ${s.konu}').join('; ')}',
  ].join('\n');
}

/// Okul ya da DYK formu kaydedilince gösterilen kısa sonuç. Söylenecek bir şey yoksa null.
String? islenenSonrasiMetni(List<({String ders, String konu})> yazilan, List<KonuDurumu> durumlar, List<DersSirasi> siralar) {
  final satirlar = <String>[];
  for (final y in yazilan) {
    final k = durumlar.where((d) => dersKoku(d.ders) == dersKoku(y.ders) && konuEslesir(d.konu, y.konu)).firstOrNull;
    final sirada = siradakiKonu(y.ders, [y.konu], siralar);
    final parcalar = [
      if (k != null && k.yanlis > 0) 'bu konuda ${k.yanlis} yanlış/boşun var',
      if (k?.siradakiTest case final t?) 'test: ${t.kitap}, ${t.siradaki}',
      if (sirada != null) 'sırada muhtemelen $sirada',
    ];
    if (parcalar.isNotEmpty) satirlar.add('${y.ders}: ${parcalar.join(' · ')}');
  }
  return satirlar.isEmpty ? null : satirlar.take(4).join('\n');
}
