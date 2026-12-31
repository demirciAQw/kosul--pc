/// Telefonun Claude'a sormadan cevapladığı mesajlar (saf Dart). Yalnız mesajın TAMAMI tanınan bir
/// kalıpsa: içinde başka bir söz varsa mesaj koça gider. Cevap kayıtlardan çıkar, token harcamaz.
library;

import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../yapilacaklar/domain/yapilacak.dart';
import 'koc_secim.dart' show sadeHarf;
import 'koc_sorular.dart' show SoruOlayi;

/// Telefonun cevabının kaynağı (`koc_sohbet.kaynak`): koç bunu kendi sözü gibi görür.
const kocTelefonKaynagi = 'telefon';

sealed class YerelIstek {
  const YerelIstek();
}

class YerelAlarm extends YerelIstek {
  const YerelAlarm(this.zaman);
  final DateTime zaman;
}

class YerelDersler extends YerelIstek {
  const YerelDersler(this.gun);
  final DateTime gun;
}

/// "Bugün ne çalışayım": konu durumundan telefonda yazılır.
class YerelPlan extends YerelIstek {
  const YerelPlan();
}

class YerelOdevler extends YerelIstek {
  const YerelOdevler();
}

class YerelCalisma extends YerelIstek {
  const YerelCalisma();
}

class YerelEkran extends YerelIstek {
  const YerelEkran();
}

/// "23 30 da yattım 6 45 te kalktım". Dakikalar gün başından.
class YerelUyku extends YerelIstek {
  const YerelUyku(this.yatti, this.kalkti);
  final int yatti;
  final int kalkti;
  int get sureDk => (kalkti - yatti + 1440) % 1440;
}

/// "Okulum bitti", "DYK'dan çıktım", "etütten çıktım": telefon o çıkışın sorusunu hemen sorar.
class YerelCikis extends YerelIstek {
  const YerelCikis(this.olay);
  final SoruOlayi olay;
}

class YerelSoz extends YerelIstek {
  const YerelSoz(this.cevap);
  final String cevap;
}

const _gunler = {'pazartesi': 1, 'sali': 2, 'carsamba': 3, 'persembe': 4, 'cuma': 5, 'cumartesi': 6, 'pazar': 7};
final _alarm = RegExp(r'^(?:(yarin|bugun) )?(?:(sabah|aksam|gece|oglen) )?(?:saat )?(\d{1,2})(?:[ :.](\d{2}))?(?: ?(?:ya|ye|a|e))?(?: icin)?(?: bana)?(?: bir| bi)? alarm (?:kur|kursana|kurar misin|kurabilir misin|ayarla)$');
final _dersler = RegExp('^(yarin|bugun|${_gunler.keys.join('|')})(?: gunu)?(?: benim)?(?: hangi ders(?:ler)?(?: var| vardi)?| dersler(?:im)?(?: ne| neler| neydi)?| ders program(?:i|im)?(?: ne| nasil)?| ne ders(?:i|im)? var)\$');
final _odevler = RegExp(r'^(?:(?:benim )?(?:(?:ne|hangi) odev(?:im|ler|lerim)? var|odev(?:im|ler|lerim) (?:neler|ne|neydi))|odev(?:im)? var mi|yapilacaklar(?:im)?(?: neler| ne)?)$');
final _plan = RegExp(r'^(?:(?:bugun|bu aksam) )?ne calisayim$');
final _calisma = RegExp(r'^bugun (?:kac saat|ne kadar|kac dakika) calistim$');
final _ekran = RegExp(r'^bugun (?:(?:kac saat|ne kadar) telefon(?:da|a) (?:kaldim|baktim|gecirdim)|telefonda (?:kac saat|ne kadar)(?: vakit)? (?:kaldim|gecirdim)|ekran surem (?:ne|kac|ne kadar))$');
final _tesekkur = RegExp(r'^(?:tamam |tmm |ok |cok )?(?:tesekkurler|tesekkur ederim|tesekkur|sagol|sag ol|saol|eyvallah|tsk|tsklr)$');
final _tamam = RegExp(r'^(?:tamam|tmm|ok|okey|peki|olur|tamamdir)$');

final _cikis = RegExp(r'^(?:(?:ben|bugun|simdi|yeni|koc|hocam|az once) )*(?:(okul)(?:um|dan|umdan)?|(dyk|kurs)(?: ?(?:m|im|um|den|dan|tan|umdan|mden|imden))?|(etut|etud)(?:um|ten|umden)?) (?:bitti|ciktim|geldim|dondum)(?: koc| hocam)?$');

const _saatKalibi = r'(\d{1,2})(?:[ :.](\d{2}))?(?: ?(?:da|de|ta|te))?';
final _uyku = RegExp('^(gunaydin )?(?:dun (?:gece |aksam )?|gece )?(?:saat )?$_saatKalibi (?:yattim|uyudum) (?:ve )?(?:sabah )?(?:saat )?$_saatKalibi (?:kalktim|uyandim)\$');

/// Akşam 8 ile gece 4 arası yatış ve 5 ile 14 saat arası uyku; gerisini koç konuşur.
YerelUyku? _uykuCoz(RegExpMatch u) {
  int? dk(String? s, String? d) => int.parse(s!) > 23 || int.parse(d ?? '0') > 59 ? null : int.parse(s) * 60 + int.parse(d ?? '0');
  var y = dk(u[2], u[3]);
  final k = dk(u[4], u[5]);
  if (y == null || k == null || k < 4 * 60 || k > 14 * 60) return null;
  if (y >= 8 * 60 && y < 13 * 60) y = (y + 720) % 1440;
  if (y > 4 * 60 && y < 20 * 60) return null;
  final r = YerelUyku(y, k);
  return r.sureDk < 5 * 60 || r.sureDk > 14 * 60 ? null : r;
}

/// Mesajı telefon cevaplayabiliyorsa ne istendiği; değilse null. [sonKoc]: koçun son sözü.
YerelIstek? yerelIstek(String mesaj, DateTime simdi, {String sonKoc = ''}) {
  if (mesaj.length > 60 || mesaj.contains('\n')) return null;
  final m = sadeHarf(mesaj).replaceAll(RegExp("[!?,;'’]"), ' ').replaceAll(RegExp(r'\.+$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final gun = DateTime(simdi.year, simdi.month, simdi.day);
  if (_alarm.firstMatch(m) case final a?) {
    final z = _alarmZamani(a, simdi);
    return z == null ? null : YerelAlarm(z);
  }
  if (_dersler.firstMatch(m) case final d?) {
    final ad = d[1]!;
    final fark = ad == 'bugun' ? 0 : ad == 'yarin' ? 1 : (_gunler[ad]! - simdi.weekday + 7) % 7;
    return YerelDersler(DateTime(gun.year, gun.month, gun.day + fark));
  }
  if (_uyku.firstMatch(m) case final u?) return _uykuCoz(u);
  if (_cikis.firstMatch(m) case final c?) return YerelCikis(c[1] != null ? SoruOlayi.okul : c[2] != null ? SoruOlayi.kurs : SoruOlayi.calisma);
  if (_plan.hasMatch(m)) return const YerelPlan();
  if (_odevler.hasMatch(m)) return const YerelOdevler();
  if (_calisma.hasMatch(m)) return const YerelCalisma();
  if (_ekran.hasMatch(m)) return const YerelEkran();
  // Koçun sorusuna verilen "tamam" bir cevaptır: koça gider.
  if (sonKoc.contains('?')) return null;
  if (_tesekkur.hasMatch(m)) return const YerelSoz('Rica ederim.');
  if (_tamam.hasMatch(m) && sonKoc.isNotEmpty) return const YerelSoz('Tamamdır.');
  return null;
}

/// Sabah mı akşam mı belli değilse null (koç sorar).
DateTime? _alarmZamani(RegExpMatch a, DateTime simdi) {
  var s = int.parse(a[3]!);
  final d = int.parse(a[4] ?? '0');
  if (s > 23 || d > 59) return null;
  switch (a[2]) {
    case 'sabah' when s >= 4 && s <= 11:
      break;
    case 'aksam' when s >= 4 && s <= 11:
      s += 12;
    case 'gece' when s >= 9 && s <= 11:
      s += 12;
    case 'gece' when s <= 4:
      break;
    case null when s >= 13:
      break;
    default:
      return null;
  }
  final ek = a[1] == 'yarin' ? 1 : 0;
  var z = DateTime(simdi.year, simdi.month, simdi.day + ek, s, d);
  if (!z.isAfter(simdi)) {
    if (a[1] != null) return null;
    z = DateTime(z.year, z.month, z.day + 1, s, d);
  }
  return z;
}

String _gunAdi(DateTime gun, DateTime simdi) {
  final fark = DateTime.utc(gun.year, gun.month, gun.day).difference(DateTime.utc(simdi.year, simdi.month, simdi.day)).inDays;
  return fark == 0 ? 'Bugün' : fark == 1 ? 'Yarın' : gunAdlari[gun.weekday - 1];
}

/// Takvim boşsa null: koç programını sorar.
String? derslerCevabi(Iterable<TakvimKalemi> takvim, DateTime gun, DateTime simdi) {
  if (!takvim.any((k) => k.tur == TakvimTuru.ders)) return null;
  final l = [for (final k in gununKalemleri(takvim, gun)) if (k.tur == TakvimTuru.ders) k]..sort((a, b) => a.baslangicDk.compareTo(b.baslangicDk));
  final ad = _gunAdi(gun, simdi);
  return l.isEmpty ? '$ad ders yok.' : '$ad ${l.length} ders:\n${[for (final k in l) '- ${saatMetni(k.baslangicDk)} ${k.baslik}'].join('\n')}';
}

String odevlerCevabi(Iterable<Yapilacak> hepsi, DateTime simdi) {
  final l = [for (final y in yapilacakSirala(hepsi, simdi)) if (y.acik && y.basladi(simdi) && !y.isaretli(simdi)) y];
  if (l.isEmpty) return 'Açık ödevin ya da görevin yok.';
  String son(Yapilacak y) => switch (y.kalanGun(simdi)) {
        null => '',
        < 0 => ' (teslimi geçti)',
        0 => ' (bugün)',
        1 => ' (yarın)',
        final k => ' ($k gün var)',
      };
  return ['${l.length} iş açık:', for (final y in l.take(8)) '- ${y.baslik}${son(y)}', if (l.length > 8) '${l.length - 8} iş daha Bugün sayfasında.'].join('\n');
}

/// "06:45".
String dkSaat(int dk) => '${(dk ~/ 60).toString().padLeft(2, '0')}:${(dk % 60).toString().padLeft(2, '0')}';

String uykuCevabi(YerelUyku u, Iterable<Yapilacak> hepsi, DateTime simdi) {
  final l = [for (final y in yapilacakSirala(hepsi, simdi)) if (y.acik && y.basladi(simdi) && !y.isaretli(simdi)) if (y.kalanGun(simdi) case final k? when k <= 1) y];
  return '${simdi.hour < 12 ? 'Günaydın, ' : ''}${u.sureDk ~/ 60} saat${u.sureDk % 60 == 0 ? '' : ' ${u.sureDk % 60} dakika'} uyumuşsun (${dkSaat(u.yatti)}–${dkSaat(u.kalkti)}).'
      '${l.isEmpty ? '' : ' Yakın iş: ${l.take(2).map((y) => '${y.baslik} (${switch (y.kalanGun(simdi)!) { 0 => 'bugün', 1 => 'yarın', _ => 'teslimi geçti' }})').join(', ')}.'}';
}

String calismaCevabi(Iterable<(DateTime, DateTime)> oturumlar, DateTime simdi) {
  final bas = DateTime(simdi.year, simdi.month, simdi.day);
  var dk = 0, n = 0;
  for (final (a, z) in oturumlar) {
    if (a.isBefore(bas)) continue;
    dk += (z.isAfter(simdi) ? simdi : z).difference(a).inMinutes;
    n++;
  }
  if (n == 0) return 'Bugün uygulamada kayıtlı çalışma oturumun yok.';
  return 'Bugün $n oturumda ${dk >= 60 ? '${dk ~/ 60} saat${dk % 60 == 0 ? '' : ' ${dk % 60} dakika'}' : '$dk dakika'} çalıştın.';
}

/// Koçun "Şu an" bölümüne giren çalışma saatleri: süren, son [once] içinde biten ve [sonra] içinde başlayacak.
List<CalismaSaati> yakinCalismalar(List<CalismaSaati> l, DateTime simdi, {Duration once = const Duration(hours: 3), Duration sonra = const Duration(hours: 3)}) =>
    [for (final c in l) if (c.bit.isAfter(simdi.subtract(once)) && c.bas.isBefore(simdi.add(sonra))) c];
