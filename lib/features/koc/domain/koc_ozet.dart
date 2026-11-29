/// Koça giden ÖZET (saf Dart). Her metrikte örnek sayısı (n) yazılır; eşik altında
/// hüküm verilmez: "veri yetersiz (n=…)". Eşikler koç kurallarındandır.
library;

import 'koc_veri.dart';

const ozetOturumEsigi = 5;
const ozetKonuEsigi = 8;
const ozetDenemeEsigi = 3;
const ozetDuyguGunEsigi = 14;
const ozetUykuGeceEsigi = 5;
const ozetVarsayilanSinir = 1500;
const ozetKisaltildi = '(kısaltıldı)';

/// Kaba token tahmini: ceil(karakter / 4).
int tahminiToken(String s) => (s.length / 4).ceil();

class _Bolum {
  const _Bolum(this.metin);
  final String metin;
}

String _f1(double x) => x.toStringAsFixed(1).replaceAll('.', ',');

/// Öncelik sırası yüksekten düşüğe; sınır aşılırsa sondan bölüm atılır.
String kocOzet(KocVeri v, {int sinir = ozetVarsayilanSinir}) {
  final bolumler = <_Bolum>[
    _Bolum(_calisma(v)),
    _Bolum(_konular(v)),
    _Bolum(_denemeler(v)),
    _Bolum(_duygu(v)),
    if (v.uyku != null) _Bolum(_uyku(v)),
    _Bolum(_plan(v)),
    _Bolum(_nedenler(v)),
    _Bolum(_saatDilimleri(v)),
  ];
  const baslik = 'ÖZET (n = örnek sayısı)';
  String birlestir(int adet, {required bool kisaltildi}) =>
      [baslik, for (var i = 0; i < adet; i++) bolumler[i].metin, if (kisaltildi) ozetKisaltildi].join('\n');
  var adet = bolumler.length;
  var s = birlestir(adet, kisaltildi: false);
  while (tahminiToken(s) > sinir && adet > 1) {
    adet--;
    s = birlestir(adet, kisaltildi: true);
  }
  if (tahminiToken(s) > sinir) {
    // Tek bölüm bile sığmıyor: karakter sınırından kes.
    final izin = (sinir * 4 - ozetKisaltildi.length - 1).clamp(0, 1 << 30);
    s = '${s.substring(0, izin.clamp(0, s.length))}\n$ozetKisaltildi';
  }
  return s;
}

String _calisma(KocVeri v) {
  final son30 = v.simdi.subtract(const Duration(days: 30));
  final son7 = v.simdi.subtract(const Duration(days: 7));
  final o30 = [for (final o in v.oturumlar) if (!o.basla.isBefore(son30)) o];
  final o7 = [for (final o in o30) if (!o.basla.isBefore(son7)) o];
  if (o30.length < ozetOturumEsigi) return 'Çalışma: veri yetersiz (n=${o30.length} oturum, 30 gün)';
  final t7 = o7.fold<int>(0, (a, o) => a + o.dakika);
  final t30 = o30.fold<int>(0, (a, o) => a + o.dakika);
  final gunler = {for (final o in o30) gunAnahtari(o.basla)}.length;
  return 'Çalışma: son 7 gün $t7 dk (n=${o7.length} oturum); son 30 gün $t30 dk (n=${o30.length} oturum, $gunler günde); '
      'oturum başı ort. ${(t30 / o30.length).round()} dk';
}

String _konular(KocVeri v) {
  final by = <String, List<SoruOzu>>{};
  for (final s in v.sorular) {
    final konu = (s.konu ?? '').trim();
    by.putIfAbsent(konu.isEmpty ? s.ders : '${s.ders} / $konu', () => []).add(s);
  }
  final yeterli = [for (final e in by.entries) if (e.value.length >= ozetKonuEsigi) e];
  if (yeterli.isEmpty) {
    final enCok = by.values.fold<int>(0, (a, l) => l.length > a ? l.length : a);
    return 'Konular: veri yetersiz (n=$enCok soru en çok, eşik $ozetKonuEsigi; ${v.sorular.length} soru toplam)';
  }
  double oran(MapEntry<String, List<SoruOzu>> e) => e.value.where((s) => s.hata).length / e.value.length;
  yeterli.sort((a, b) {
    final c = oran(b).compareTo(oran(a));
    return c != 0 ? c : b.value.length.compareTo(a.value.length);
  });
  final az = by.length - yeterli.length;
  final satirlar = [
    for (final e in yeterli.take(5))
      '- ${e.key}: ${e.value.length} soru, ${e.value.where((s) => s.hata).length} yanlış/boş (%${(oran(e) * 100).round()})',
  ];
  return 'Konular (en zayıf, eşik $ozetKonuEsigi soru):\n${satirlar.join('\n')}${az > 0 ? '\n($az konuda veri yetersiz, n<$ozetKonuEsigi)' : ''}';
}

String _denemeler(KocVeri v) {
  final d = [...v.denemeler]..sort((a, b) => a.tarih.compareTo(b.tarih));
  if (d.length < ozetDenemeEsigi) return 'Deneme: veri yetersiz (n=${d.length})';
  final son = d.length > 5 ? d.sublist(d.length - 5) : d;
  final fark = son.last.net - son.first.net;
  return 'Deneme net (n=${d.length}; son ${son.length}): ${son.map((e) => _f1(e.net)).join(' → ')}; '
      'değişim ${fark >= 0 ? '+' : ''}${_f1(fark)}';
}

String _duygu(KocVeri v) {
  final gunler = <String, List<int>>{};
  for (final a in v.anlikNotlar) {
    if (a.mood != null) gunler.putIfAbsent(gunAnahtari(a.tarih), () => []).add(a.mood!);
  }
  if (gunler.length < ozetDuyguGunEsigi) return 'Ruh hali: veri yetersiz (n=${gunler.length} gün, eşik $ozetDuyguGunEsigi)';
  final ort = [for (final l in gunler.values) l.reduce((a, b) => a + b) / l.length];
  final hepsi = ort.reduce((a, b) => a + b) / ort.length;
  return 'Ruh hali (1-5): ort. ${_f1(hepsi)} (n=${gunler.length} gün)';
}

String _uyku(KocVeri v) {
  final u = v.uyku ?? const <UykuGecesi>[];
  if (u.length < ozetUykuGeceEsigi) return 'Uyku: veri yetersiz (n=${u.length} gece, eşik $ozetUykuGeceEsigi)';
  final ort = u.fold<int>(0, (a, g) => a + g.dakika) / u.length;
  final kisa = u.where((g) => g.dakika < 360).length;
  return 'Uyku: ort. ${_f1(ort / 60)} saat (n=${u.length} gece); 6 saatten kısa $kisa gece';
}

String _plan(KocVeri v) {
  if (v.planlar.isEmpty) return 'Plan: sürmekte olan plan yok (n=0)';
  final satirlar = [
    for (final p in v.planlar.take(3))
      '- ${p.baslik}: ${p.gorevBitti}/${p.gorevToplam} görev, bitiş ${gunAnahtari(p.bitis)}',
  ];
  return 'Plan (n=${v.planlar.length}):\n${satirlar.join('\n')}';
}

String _nedenler(KocVeri v) {
  final hatalar = [for (final s in v.sorular) if (s.hata && (s.neden ?? '').isNotEmpty) s.neden!];
  if (hatalar.length < ozetKonuEsigi) return 'Hata nedenleri: veri yetersiz (n=${hatalar.length}, eşik $ozetKonuEsigi)';
  final sayim = <String, int>{};
  for (final n in hatalar) {
    sayim[n] = (sayim[n] ?? 0) + 1;
  }
  final sirali = sayim.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return 'Hata nedenleri (n=${hatalar.length}): ${sirali.take(4).map((e) => '${e.key} ${e.value}').join(', ')}';
}

String _saatDilimleri(KocVeri v) {
  const adlar = ['gece (00-05)', 'sabah (05-12)', 'öğleden sonra (12-18)', 'akşam (18-24)'];
  int dilim(int h) => h < 5 ? 0 : (h < 12 ? 1 : (h < 18 ? 2 : 3));
  final l = List.generate(4, (_) => <int>[]);
  for (final o in v.oturumlar) {
    l[dilim(o.basla.hour)].add(o.dakika);
  }
  final parcalar = <String>[];
  for (var i = 0; i < 4; i++) {
    if (l[i].isEmpty) continue;
    parcalar.add(l[i].length < ozetOturumEsigi
        ? '${adlar[i]}: veri yetersiz (n=${l[i].length})'
        : '${adlar[i]}: oturum başı ort. ${(l[i].reduce((a, b) => a + b) / l[i].length).round()} dk (n=${l[i].length})');
  }
  return parcalar.isEmpty ? 'Saat dilimleri: veri yetersiz (n=0)' : 'Saat dilimleri: ${parcalar.join('; ')}';
}
