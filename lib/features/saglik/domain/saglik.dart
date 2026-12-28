/// Uyku, stres ve hareket (saf Dart): kayıtlar, hangi kaynağın geçerli olduğu, koça giden özet.
///
/// Kurallar:
/// - Koça yalnız öğrencinin açtığı türler gider ([SaglikAyari]; ikisi de KAPALI başlar). Öğrencinin
///   koça kendisinin verdiği uyku ([healthSourceSaid]) paylaşım kapalıyken de gider ([kocaGidenSaglik]).
/// - Aynı günün değeri birden çok kaynaktan gelirse öğrencinin düzelttiği, sonra kendi gönderdiği
///   ekran görüntüsü, sonra telefonun sağlık kaydı, en son sözü geçerlidir. Hiçbiri öbürünün üstüne yazılmaz.
/// - Uyku, uyanılan günün kaydıdır.
library;

import 'dart:convert';

import '../../../core/database/health_tables.dart';

/// `app_meta` anahtarı (cihaza özel; eşitlenmez).
const saglikAyarAnahtari = 'saglik.koc';

/// Koçun ekran görüntüsünden yazdığı işlem satırının başı: sohbette "Düzelt" düğmesi bundan tanınır.
const saglikIslemOneki = 'Ekran görüntüsünden okudum: ';

/// Öğrencinin sözünden yazılan uyku satırının başı.
const saglikSozOneki = 'Uykunu kaydettim: ';

class SaglikAyari {
  const SaglikAyari({this.uyku = false, this.hareket = false});

  /// Uyku ve stres koça gitsin mi.
  final bool uyku;

  /// Adım ve egzersiz koça gitsin mi.
  final bool hareket;

  SaglikAyari copyWith({bool? uyku, bool? hareket}) => SaglikAyari(uyku: uyku ?? this.uyku, hareket: hareket ?? this.hareket);

  /// Açık türlerin adları.
  Set<String> get acik => {if (uyku) 'uyku', if (hareket) 'hareket'};

  String toJson() => jsonEncode({'uyku': uyku, 'hareket': hareket});

  static SaglikAyari ayristir(String? s) {
    if (s == null) return const SaglikAyari();
    try {
      final j = jsonDecode(s);
      if (j is Map) return SaglikAyari(uyku: j['uyku'] == true, hareket: j['hareket'] == true);
    } on FormatException {
      // bozuk ayar: kapalı say
    }
    return const SaglikAyari();
  }
}

/// Bir günün bir kaynaktan gelen kaydı. Bilinmeyen alan null.
class SaglikGunu {
  const SaglikGunu({
    required this.gun,
    required this.kaynak,
    this.uykuDk,
    this.uykuBas,
    this.uykuBit,
    this.uykuVerim,
    this.stresOrt,
    this.stresMaks,
    this.adim,
    this.egzersizDk,
    this.egzersiz,
  });

  /// YYYY-AA-GG.
  final String gun;
  final String kaynak;

  /// Elle düzeltmede 0 = "bu gün için yok" (yanlış değeri kaldırır). [stresOrt] için de böyle.
  final int? uykuDk;
  final DateTime? uykuBas;
  final DateTime? uykuBit;

  /// Saatin gösterdiği uyku verimi ya da puanı, 1..100.
  final int? uykuVerim;

  /// 0..100.
  final double? stresOrt;
  final double? stresMaks;
  final int? adim;
  final int? egzersizDk;

  /// Kısa döküm: "koşu 30 dk, yürüyüş 20 dk".
  final String? egzersiz;

  bool get uykuVar => (uykuDk ?? 0) > 0;
  bool get stresVar => (stresOrt ?? 0) > 0 || (stresMaks ?? 0) > 0;
  bool get hareketVar => adim != null || egzersizDk != null;
}

/// Bir günün geçerli değerleri: her tür kendi en güvenilir kaynağından.
class SaglikSecim {
  const SaglikSecim({required this.gun, this.uyku, this.stres, this.hareket, this.verim});
  final String gun;
  final SaglikGunu? uyku;
  final SaglikGunu? stres;
  final SaglikGunu? hareket;

  /// Uykunun verimi: süreyle aynı kayıtta yoksa o günün başka kaydından.
  final int? verim;
}

int saglikKaynakSirasi(String kaynak) => switch (kaynak) {
      healthSourceManual => 0,
      healthSourceScreenshot => 1,
      healthSourceConnect => 2,
      healthSourceSaid => 4,
      _ => 3,
    };

String saglikKaynakAdi(String kaynak) => switch (kaynak) {
      healthSourceManual => 'elle düzeltildi',
      healthSourceScreenshot => 'ekran görüntüsünden',
      healthSourceConnect => 'Health Connect',
      healthSourceHuaweiZip => 'Huawei dosyası',
      healthSourceSaid => 'öğrenciden',
      _ => kaynak,
    };

/// Yeniden eskiye, gün başına tek satır. Hiç geçerli değeri kalmayan gün listelenmez.
List<SaglikSecim> saglikSec(Iterable<SaglikGunu> kayitlar) {
  final gunler = <String, List<SaglikGunu>>{};
  for (final k in kayitlar) {
    (gunler[k.gun] ??= []).add(k);
  }
  final anahtarlar = gunler.keys.toList()..sort((a, b) => b.compareTo(a));
  final out = <SaglikSecim>[];
  for (final g in anahtarlar) {
    final l = gunler[g]!..sort((a, b) => saglikKaynakSirasi(a.kaynak).compareTo(saglikKaynakSirasi(b.kaynak)));
    final uyku = l.where((k) => k.uykuDk != null).firstOrNull;
    final stres = l.where((k) => k.stresOrt != null || k.stresMaks != null).firstOrNull;
    final s = SaglikSecim(
      gun: g,
      uyku: uyku?.uykuVar ?? false ? uyku : null,
      stres: stres?.stresVar ?? false ? stres : null,
      hareket: l.where((k) => k.hareketVar).firstOrNull,
      verim: uyku?.uykuVar ?? false ? l.where((k) => k.uykuVerim != null).firstOrNull?.uykuVerim : null,
    );
    if (s.uyku != null || s.stres != null || s.hareket != null) out.add(s);
  }
  return out;
}

/// Koça gidebilecek kayıtlar. Uyku paylaşımı kapalıysa yalnız öğrencinin koça söylediği uyku (ve onun
/// elle düzeltilmiş hâli) kalır; hareket kapalıysa adım ve egzersiz çıkar.
List<SaglikGunu> kocaGidenSaglik(Iterable<SaglikGunu> kayitlar, SaglikAyari ayar) {
  if (ayar.uyku && ayar.hareket) return kayitlar.toList();
  final soylenen = {for (final k in kayitlar) if (k.kaynak == healthSourceSaid && k.uykuVar) k.gun};
  return [
    for (final k in kayitlar)
      () {
        final uyku = ayar.uyku || (soylenen.contains(k.gun) && (k.kaynak == healthSourceSaid || k.kaynak == healthSourceManual));
        return SaglikGunu(
          gun: k.gun,
          kaynak: k.kaynak,
          uykuDk: uyku ? k.uykuDk : null,
          uykuBas: uyku ? k.uykuBas : null,
          uykuBit: uyku ? k.uykuBit : null,
          uykuVerim: uyku ? k.uykuVerim : null,
          stresOrt: ayar.uyku ? k.stresOrt : null,
          stresMaks: ayar.uyku ? k.stresMaks : null,
          adim: ayar.hareket ? k.adim : null,
          egzersizDk: ayar.hareket ? k.egzersizDk : null,
          egzersiz: ayar.hareket ? k.egzersiz : null,
        );
      }(),
  ];
}

String _iki(int n) => n.toString().padLeft(2, '0');

/// Yerel gün anahtarı: YYYY-AA-GG.
String saglikGunAnahtari(DateTime t) {
  final l = t.toLocal();
  return '${l.year}-${_iki(l.month)}-${_iki(l.day)}';
}

/// 400 → "6 sa 40 dk"
String sureMetni(int dk) => dk < 60
    ? '$dk dk'
    : dk % 60 == 0
        ? '${dk ~/ 60} sa'
        : '${dk ~/ 60} sa ${dk % 60} dk';

/// "6:40" → 400. Biçim bozuksa null.
int? sureCoz(String s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  final dk = int.parse(m[2]!);
  return dk > 59 ? null : int.parse(m[1]!) * 60 + dk;
}

/// Koç bundan eski bir günün ekran görüntüsünü yazmaz (gün).
const enEskiEkranGunu = 60;

/// Bir gecelik uyku için kabul edilen süre (dakika).
const enAzUykuDk = 10, enCokUykuDk = 20 * 60;

String _binlik(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

const _gunKisa = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];

/// "2026-12-27" → "27 Aralık"
String saglikGunAdi(String gun) {
  final d = DateTime.tryParse(gun);
  return d == null ? gun : '${d.day} ${_aylar[d.month - 1]}';
}

String _saat(DateTime t) {
  final l = t.toLocal();
  return '${_iki(l.hour)}:${_iki(l.minute)}';
}

String uykuMetni(SaglikGunu k, [int? verim]) =>
    '${sureMetni(k.uykuDk ?? 0)}${k.uykuBas == null || k.uykuBit == null ? '' : ' (${_saat(k.uykuBas!)}–${_saat(k.uykuBit!)})'}'
    '${(verim ?? k.uykuVerim) == null ? '' : ', verim %${verim ?? k.uykuVerim}'}';

String stresMetni(SaglikGunu k) => [
      if (k.stresOrt != null) 'ortalama ${k.stresOrt!.round()}',
      if (k.stresMaks != null) 'en yüksek ${k.stresMaks!.round()}',
    ].join(', ');

String hareketMetni(SaglikGunu k) => [
      if (k.adim != null) '${_binlik(k.adim!)} adım',
      if ((k.egzersizDk ?? 0) > 0) 'egzersiz ${sureMetni(k.egzersizDk!)}${k.egzersiz == null ? '' : ' (${k.egzersiz})'}',
    ].join(', ');

/// Koçun bağlamına giren bölüm: dün ve bugün satır satır, son [gun] gün ortalama olarak (gerisi
/// `tablo_oku` ile). Koça gidecek bir şey yoksa boş metin.
String saglikOzeti(Iterable<SaglikGunu> kayitlar, {required DateTime simdi, required SaglikAyari ayar, int gun = 7}) {
  final bugun = saglikGunAnahtari(simdi), dun = saglikGunAnahtari(DateTime(simdi.year, simdi.month, simdi.day - 1));
  final bas = saglikGunAnahtari(DateTime(simdi.year, simdi.month, simdi.day - (gun - 1)));
  final secim = [
    for (final s in saglikSec(kocaGidenSaglik(kayitlar, ayar)))
      if (s.gun.compareTo(bas) >= 0 && s.gun.compareTo(bugun) <= 0) s,
  ];
  if (!ayar.uyku && !ayar.hareket && secim.isEmpty) return '';
  final satirlar = <String>[];
  for (final s in secim) {
    if (s.gun != bugun && s.gun != dun) continue;
    final d = DateTime.parse(s.gun);
    final parcalar = [
      if (s.uyku != null) 'uyku ${uykuMetni(s.uyku!, s.verim)} [${saglikKaynakAdi(s.uyku!.kaynak)}]',
      if (s.stres != null) 'stres ${stresMetni(s.stres!)} /100 [${saglikKaynakAdi(s.stres!.kaynak)}]',
      if (s.hareket != null && hareketMetni(s.hareket!).isNotEmpty) hareketMetni(s.hareket!),
    ];
    if (parcalar.isEmpty) continue;
    satirlar.add('- ${s.gun} ${_gunKisa[d.weekday - 1]}${s.gun == bugun ? ' (bugün, şu ana kadar)' : ''}: ${parcalar.join('; ')}');
  }
  int ort(List<int> l) => (l.reduce((a, b) => a + b) / l.length).round();
  final uykular = [for (final s in secim) if (s.uyku != null) s.uyku!.uykuDk!];
  final verimler = [for (final s in secim) if (s.verim != null) s.verim!];
  final adimlar = [for (final s in secim) if (s.gun != bugun && s.hareket?.adim != null) s.hareket!.adim!];
  final ortalamalar = [
    if (uykular.length >= 3) 'uyku ${sureMetni(ort(uykular))} (n=${uykular.length})',
    if (verimler.length >= 3) 'verim %${ort(verimler)} (n=${verimler.length})',
    if (adimlar.length >= 3) '${_binlik(ort(adimlar))} adım (n=${adimlar.length})',
  ];
  if (ortalamalar.isNotEmpty) satirlar.add('Son $gun gün ortalaması: ${ortalamalar.join(', ')}');
  if (satirlar.isEmpty) satirlar.add('Henüz kayıt yok.');
  if (!ayar.uyku) {
    satirlar.add('Saatinin uyku kaydı ve stres paylaşılmıyor: görüntüsünü isteme.');
  } else if (!secim.any((s) => s.gun == bugun && s.uyku != null)) {
    satirlar.add('Bu sabah biten gecenin uykusu kayıtlı değil.');
  }
  return satirlar.join('\n');
}

/// Kaynaktan okunan ham uyku kaydı.
class HamUyku {
  const HamUyku({required this.bas, required this.bit, required this.dk, required this.paket});
  final DateTime bas;
  final DateTime bit;

  /// Uyunan dakika (uyanık evreler hariç).
  final int dk;
  final String paket;
}

class HamEgzersiz {
  const HamEgzersiz({required this.bas, required this.bit, required this.tur});
  final DateTime bas;
  final DateTime bit;
  final String tur;
  int get dk => bit.difference(bas).inMinutes;
}

bool huaweiPaketi(String paket) => paket.startsWith('com.huawei.') || paket.startsWith('com.hihonor.');

/// Akşam bu saatten sonra biten uyku ertesi güne aittir (erken yatıp gece bölünen uyku).
const _geceBaslangici = 20;

/// Bölünmüş gece: araları bu kadar kısa olan parçalar tek uykudur; daha uzağı şekerlemedir.
const _enUzunBolunme = Duration(minutes: 90);

String _uykuGunu(DateTime bit) {
  final l = bit.toLocal();
  return saglikGunAnahtari(l.hour >= _geceBaslangici ? DateTime(l.year, l.month, l.day + 1) : l);
}

/// En uzun parça ve ona bitişik olanlar. Üst üste binen kayıtlardan uzunu sayılır; şekerleme girmez.
({int dk, DateTime bas, DateTime bit}) _gece(List<HamUyku> kayitlar) {
  final l = kayitlar.toList()..sort((a, b) => b.dk.compareTo(a.dk));
  var bas = l.first.bas, bit = l.first.bit, dk = l.first.dk;
  final kalan = l.sublist(1);
  for (var degisti = true; degisti;) {
    degisti = false;
    for (final u in kalan.toList()) {
      if (u.bas.isBefore(bit) && bas.isBefore(u.bit)) {
        kalan.remove(u);
        continue;
      }
      final ara = u.bit.isAfter(bas) ? u.bas.difference(bit) : bas.difference(u.bit);
      if (ara > _enUzunBolunme) continue;
      kalan.remove(u);
      dk += u.dk;
      if (u.bas.isBefore(bas)) bas = u.bas;
      if (u.bit.isAfter(bit)) bit = u.bit;
      degisti = true;
    }
  }
  return (dk: dk, bas: bas, bit: bit);
}

/// Ham kayıtlardan gün satırları (kaynak: Health Connect). Aynı geceyi iki uygulama yazmışsa tek
/// uygulamanınki alınır: Huawei varsa o, yoksa en uzun olan.
List<SaglikGunu> saglikGunleri({List<HamUyku> uyku = const [], List<(String gun, int adim)> adim = const [], List<HamEgzersiz> egzersiz = const []}) {
  final uykular = <String, Map<String, List<HamUyku>>>{};
  for (final u in uyku) {
    if (u.dk < enAzUykuDk || u.dk > enCokUykuDk || !u.bit.isAfter(u.bas)) continue;
    ((uykular[_uykuGunu(u.bit)] ??= {})[u.paket] ??= []).add(u);
  }
  final gunUyku = <String, ({int dk, DateTime bas, DateTime bit})>{};
  for (final e in uykular.entries) {
    ({int dk, DateTime bas, DateTime bit})? secilen;
    var huawei = false;
    for (final p in e.value.entries) {
      final gece = _gece(p.value);
      final h = huaweiPaketi(p.key);
      if (secilen == null || (h && !huawei) || (h == huawei && gece.dk > secilen.dk)) {
        secilen = gece;
        huawei = h;
      }
    }
    if (secilen != null) gunUyku[e.key] = secilen;
  }

  final gunAdim = {for (final (g, n) in adim) g: n};

  final gunEgz = <String, List<HamEgzersiz>>{};
  for (final x in egzersiz.toList()..sort((a, b) => b.dk.compareTo(a.dk))) {
    if (x.dk < 1 || x.dk > 24 * 60) continue;
    final l = gunEgz[saglikGunAnahtari(x.bas)] ??= [];
    // Saat ve telefon aynı antrenmanı ayrı ayrı yazabilir: çakışanın uzunu kalır.
    if (!l.any((y) => x.bas.isBefore(y.bit) && y.bas.isBefore(x.bit))) l.add(x);
  }

  final gunler = {...gunUyku.keys, ...gunAdim.keys, ...gunEgz.keys}.toList()..sort();
  return [
    for (final g in gunler)
      SaglikGunu(
        gun: g,
        kaynak: healthSourceConnect,
        uykuDk: gunUyku[g]?.dk,
        uykuBas: gunUyku[g]?.bas,
        uykuBit: gunUyku[g]?.bit,
        adim: gunAdim[g],
        egzersizDk: gunEgz[g]?.fold<int>(0, (t, x) => t + x.dk),
        egzersiz: _egzersizDokumu(gunEgz[g]),
      ),
  ];
}

String? _egzersizDokumu(List<HamEgzersiz>? l) {
  if (l == null || l.isEmpty) return null;
  final tur = <String, int>{};
  for (final x in l) {
    tur[x.tur] = (tur[x.tur] ?? 0) + x.dk;
  }
  final s = tur.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return s.take(3).map((e) => '${e.key} ${sureMetni(e.value)}').join(', ');
}
