import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/text/turkish_text.dart';
import '../domain/kisa_kimlik.dart';
import '../domain/koc_ara.dart';

/// Bir sorunun koç için kısa tarifi.
class SoruOzeti {
  const SoruOzeti({this.konu = '', this.beceri = '', this.hata = '', this.ozet = ''});
  final String konu;
  final String beceri;
  final String hata;
  final String ozet;
}

/// Ekten kesilen kutu: [sol, üst, sağ, alt], binde. Null: ekin tamamı.
typedef SoruKutusu = List<int>?;

String _kutuMetni(SoruKutusu k, int? sayfa) => '${sayfa == null ? '' : '$sayfa:'}${k == null ? '' : k.join(',')}';

/// Yazılarak sorulan sorunun `ek` yerine geçen anahtarı.
const yaziliSoruOneki = 'metin:';
String yaziliSoruAnahtari(String metin) => normalizeTr(metin).replaceAll(RegExp(r'\s+'), ' ').trim();

/// İki kutu aynı soruyu mu gösteriyor: örtüşen alan, ikisinin kapladığı alanın %70'inden fazlaysa.
/// Aynı paragrafa bağlı iki sorunun kutusu paragrafı paylaşır ama bu kadar örtüşmez.
bool ayniKutu(SoruKutusu a, SoruKutusu b) {
  if (a == null || b == null) return a == null && b == null;
  int alan(List<int> k) => (k[2] - k[0]) * (k[3] - k[1]);
  final g = (a[2] < b[2] ? a[2] : b[2]) - (a[0] > b[0] ? a[0] : b[0]);
  final y = (a[3] < b[3] ? a[3] : b[3]) - (a[1] > b[1] ? a[1] : b[1]);
  if (g <= 0 || y <= 0) return false;
  return g * y * 10 > (alan(a) + alan(b) - g * y) * 7;
}

/// Kutuyu denetler ve biraz genişletir (koçun ölçüsü birkaç piksel kayabilir). Anlamsız kutu null
/// döner: sorunun yarısını kesmektense fotoğrafın tamamı kaydedilir.
SoruKutusu kutuCoz(Object? v) {
  if (v is! List || v.length != 4 || v.any((x) => x is! num)) return null;
  final k = [for (final x in v) (x as num).round().clamp(0, 1000)];
  if (k[2] - k[0] < 40 || k[3] - k[1] < 20) return null;
  if (k[2] - k[0] > 960 && k[3] - k[1] > 960) return null;
  const pay = 12;
  return [(k[0] - pay).clamp(0, 1000), (k[1] - pay).clamp(0, 1000), (k[2] + pay).clamp(0, 1000), (k[3] + pay).clamp(0, 1000)];
}

/// `soru_ozetleri`: koçun sorulara koyduğu, öğrencinin görmediği kısa tarif. Aramalar telefonda yapılır;
/// Claude'a yalnız eşleşen birkaç satır gider.
class KocSoruDefteri {
  KocSoruDefteri(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Boş verilen alan değişmez. Satır yoksa açılır.
  Future<void> yaz(String id, {String? konu, String? beceri, String? hata, String? ozet, String? ek, SoruKutusu kutu, int? sayfa}) async {
    final t = _clock();
    String? d(String? s) => s == null || s.trim().isEmpty ? null : (s.trim().length > 200 ? '${s.trim().substring(0, 199)}…' : s.trim());
    final eski = await (_db.select(_db.soruOzetleri)..where((x) => x.id.equals(id))).getSingleOrNull();
    if (eski == null) {
      if ([konu, beceri, hata, ozet, ek].every((x) => d(x) == null)) return;
      await _db.into(_db.soruOzetleri).insert(SoruOzetleriCompanion.insert(
            id: id,
            konu: Value(d(konu) ?? ''),
            beceri: Value(d(beceri) ?? ''),
            hata: Value(d(hata) ?? ''),
            ozet: d(ozet) ?? '',
            ek: Value(ek),
            kutu: Value(ek == null ? null : _kutuMetni(kutu, sayfa)),
            createdAt: t,
            updatedAt: t,
          ));
      return;
    }
    Value<String> v(String? s) => d(s) == null ? const Value.absent() : Value(d(s)!);
    await (_db.update(_db.soruOzetleri)..where((x) => x.id.equals(id)))
        .write(SoruOzetleriCompanion(konu: v(konu), beceri: v(beceri), hata: v(hata), ozet: v(ozet), updatedAt: Value(t)));
  }

  /// Bu ekin bu yerinden daha önce kaydedilmiş, silinmemiş kart. [belirsiz]: bu ekten kart var ama
  /// kutu verilmediği için aynı soru mu bilinemiyor.
  Future<({String? id, bool belirsiz})> kayitli(String ek, SoruKutusu kutu, int? sayfa, {int? soruNo, String? ozet}) async {
    var belirsiz = false;
    for (final r in await _db.customSelect('SELECT o.id, o.kutu, o.ozet, c.question_no FROM soru_ozetleri o JOIN question_cards c ON c.id = o.id WHERE o.ek = ?', variables: [Variable.withString(ek)]).get()) {
      final id = r.data['id'] as String;
      if (ek.startsWith(yaziliSoruOneki)) return (id: id, belirsiz: false);
      final p = (r.data['kutu'] as String? ?? '').split(':');
      final s = p.length > 1 ? int.tryParse(p.first) : null;
      if (s != sayfa) continue;
      final k = [for (final x in p.last.split(',')) if (int.tryParse(x) case final n?) n];
      final eski = k.length == 4 ? k : null;
      final no = (r.data['question_no'] as num?)?.toInt();
      // Soru numarası ikisinde de biliniyorsa o belirler.
      if (soruNo != null && no != null && soruNo != no) continue;
      final ayni = (soruNo != null && soruNo == no) || (ozet != null && normalizeTr(ozet) == normalizeTr(r.data['ozet'] as String));
      if (kutu != null && eski != null ? ayniKutu(kutu, eski) : ayni) return (id: id, belirsiz: false);
      if (kutu == null) belirsiz = true;
    }
    return (id: null, belirsiz: belirsiz);
  }

  Future<Map<String, SoruOzeti>> hepsi() async => {
        for (final r in await _db.select(_db.soruOzetleri).get()) r.id: SoruOzeti(konu: r.konu, beceri: r.beceri, hata: r.hata, ozet: r.ozet),
      };
}

/// Koça giden tek satır: "[ab12cd] 12.12 yanlış · AYT Kimya · Çözünürlük | Kçç hesabı | birim karıştırdı | ne sorduğu".
String soruSatiri({
  required String id,
  required DateTime tarih,
  required String durum,
  required String ders,
  String? konu,
  SoruOzeti ozet = const SoruOzeti(),
  String? neden,
  String? kaynak,
  bool foto = false,
}) {
  final k = ozet.konu.isNotEmpty ? ozet.konu : (konu ?? '');
  final parcalar = [
    k.isEmpty ? '(konusu yok)' : k,
    if (ozet.beceri.isNotEmpty) ozet.beceri,
    if (ozet.hata.isNotEmpty) ozet.hata else if (neden != null) neden,
    ozet.ozet.isEmpty ? '(tarifi yok)' : ozet.ozet,
  ];
  return '[${kisaKimlik(id)}] ${tarih.day}.${tarih.month} $durum · $ders · ${parcalar.join(' | ')}${kaynak == null ? '' : ' · $kaynak'}${foto ? '' : ' · fotoğrafsız'}';
}

/// Sözcüklerin hepsi geçiyor mu (kökle: "çözünürlüğü" da bulunur).
bool soruEslesir(String metin, String sorgu) => araEslesir(metin, [for (final w in araKelimeleri(sorgu)) w.length > 5 ? w.substring(0, 5) : w]);
