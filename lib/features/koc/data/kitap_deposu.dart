import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/kitap_okuma.dart';
import '../domain/meb_kitap.dart';

/// Bir kitabın okunma durumu.
class KitapHali {
  const KitapHali(this.kitap, {this.parca = 0, this.biten = 0, this.yolda = 0, this.olmayan = 0, this.sayfa, this.okunanSayfa = 0});
  final MebKitap kitap;
  final int parca;
  final int biten;

  /// Claude'a gitmiş, cevabı bekleniyor.
  final int yolda;

  /// İki denemede de okunamadı.
  final int olmayan;

  /// PDF'in gerçek sayfa sayısı (indirildiyse).
  final int? sayfa;
  final int okunanSayfa;

  bool get bitti => parca > 0 && biten + olmayan == parca;
  bool get gidecekVar => parca == 0 || biten + olmayan + yolda < parca;
}

/// Okumanın bütünü.
class OkumaHali {
  const OkumaHali({required this.kitaplar, this.harcanan = 0, this.ayrilan = 0});
  final List<KitapHali> kitaplar;

  /// Nano dolar.
  final int harcanan;
  final int ayrilan;

  int get toplamSayfa => kitaplar.fold(0, (t, k) => t + (k.sayfa ?? k.kitap.sayfa));
  int get okunanSayfa => kitaplar.fold(0, (t, k) => t + k.okunanSayfa);
  int get bitenKitap => kitaplar.where((k) => k.bitti).length;
  bool get hepsiBitti => kitaplar.every((k) => k.bitti);
  bool get yoldaVar => kitaplar.any((k) => k.yolda > 0);
  bool get basladi => harcanan > 0 || ayrilan > 0;

  /// Daha gönderilmemiş sayfa.
  int get kalanSayfa => toplamSayfa - okunanSayfa;
}

/// Kitap okumanın ilerlemesi ve konu notları (YEREL). Para kaydı burada tutulur: ayrılan (yolda olan
/// isteklerin en kötü hâli) ve harcanan (gelen cevaplardaki gerçek kullanım).
class KitapDeposu {
  KitapDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  static const enCokDeneme = 2;
  static const _jetonAnahtari = 'kitap_okuma.sayfa_jetonu';

  int get _simdi => _clock().millisecondsSinceEpoch;

  static KitapParcasi _parca(KitapParcaRow r) => KitapParcasi(r.kitap, r.bas, r.son, deneme: r.deneme);

  /// Kitabın parçalarını bir kez kurar. MEB kitabı yenileyip sayfa sayısı değiştiyse yalnız daha
  /// gönderilmemiş kısım yeniden bölünür; ödenmiş sayfalar olduğu gibi kalır.
  Future<void> kur(int kitap, int sayfa) => _db.transaction(() async {
        final eski = await (_db.select(_db.kitapParcalari)..where((p) => p.kitap.equals(kitap))).get();
        final son = eski.isEmpty ? 0 : eski.map((p) => p.son).reduce((a, b) => a > b ? a : b);
        if (son == sayfa) return;
        await (_db.delete(_db.kitapParcalari)..where((p) => p.kitap.equals(kitap) & p.durum.equals('bekliyor') & p.harcanan.equals(0))).go();
        final kalan = {for (final p in eski) if (p.durum != 'bekliyor' || p.harcanan > 0) p.bas};
        for (final p in kitabiBol(kitap, sayfa)) {
          if (kalan.contains(p.bas)) continue;
          await _db.into(_db.kitapParcalari).insert(KitapParcalariCompanion.insert(id: p.id, kitap: kitap, bas: p.bas, son: p.son));
        }
      });

  Future<List<KitapParcasi>> bekleyenler(int kitap) async => [
        for (final r in await (_db.select(_db.kitapParcalari)
              ..where((p) => p.kitap.equals(kitap) & p.durum.equals('bekliyor'))
              ..orderBy([(p) => OrderingTerm.asc(p.bas)]))
            .get())
          _parca(r),
      ];

  Future<({int harcanan, int ayrilan})> para() async {
    final r = await _db.customSelect('SELECT COALESCE(SUM(harcanan), 0) h, COALESCE(SUM(ayrilan), 0) a FROM kitap_parcalari').getSingle();
    return (harcanan: r.read<int>('h'), ayrilan: r.read<int>('a'));
  }

  /// Parçaların en kötü tutarını ayırır; sınır aşılacaksa HİÇBİRİNİ ayırmaz ve false döner.
  /// İstek ancak bundan sonra gider.
  Future<bool> ayir(List<KitapParcasi> l, {int sinir = okumaSiniri}) => _db.transaction(() async {
        final p = await para();
        if (p.harcanan + p.ayrilan + l.fold<int>(0, (t, x) => t + x.enCok) > sinir) return false;
        for (final x in l) {
          final n = await (_db.update(_db.kitapParcalari)..where((r) => r.id.equals(x.id) & r.durum.equals('bekliyor')))
              .write(KitapParcalariCompanion(durum: const Value('gonderiliyor'), ayrilan: Value(x.enCok), zaman: Value(_simdi)));
          if (n != 1) throw StateError('parça zaten gönderilmiş: ${x.id}');
        }
        return true;
      });

  Future<void> gonderildi(List<KitapParcasi> l, String paket) => (_db.update(_db.kitapParcalari)..where((r) => r.id.isIn([for (final x in l) x.id])))
      .write(KitapParcalariCompanion(durum: const Value('gonderildi'), paket: Value(paket), zaman: Value(_simdi)));

  /// İstek Claude'a hiç ulaşmadı: para ayrılmaz, sayfalar yeniden sıraya girer.
  Future<void> gitmedi(List<KitapParcasi> l) => (_db.update(_db.kitapParcalari)..where((r) => r.id.isIn([for (final x in l) x.id]) & r.durum.equals('gonderiliyor')))
      .write(const KitapParcalariCompanion(durum: Value('bekliyor'), ayrilan: Value(0)));

  /// Gönderilirken yarıda kalanlar (uygulama kapandı ya da bağlantı koptu): gitti mi bilinmiyor.
  Future<({List<KitapParcasi> parcalar, DateTime? zaman})> belirsiz() async {
    final l = await (_db.select(_db.kitapParcalari)..where((p) => p.durum.equals('gonderiliyor'))).get();
    return (
      parcalar: [for (final r in l) _parca(r)],
      zaman: l.isEmpty ? null : DateTime.fromMillisecondsSinceEpoch(l.map((r) => r.zaman).reduce((a, b) => a < b ? a : b)),
    );
  }

  /// Cevabı beklenen toplu işlemler.
  Future<Set<String>> paketler() async => {
        for (final r in await _db.customSelect("SELECT DISTINCT paket FROM kitap_parcalari WHERE durum = 'gonderildi' AND paket IS NOT NULL").get()) r.read<String>('paket'),
      };

  Future<Set<String>> bilinenPaketler() async => {
        for (final r in await _db.customSelect('SELECT DISTINCT paket FROM kitap_parcalari WHERE paket IS NOT NULL').get()) r.read<String>('paket'),
      };

  /// Bir toplu işlemin sonuçlarını TEK işlemde yazar: notlar ve para birlikte. Aynı sonuç ikinci kez
  /// gelirse bir şey değişmez.
  Future<void> sonucYaz(String paket, List<PaketSonucu> l) => _db.transaction(() async {
        final acik = {
          for (final r in await (_db.select(_db.kitapParcalari)..where((p) => p.paket.equals(paket) & p.durum.equals('gonderildi'))).get()) r.id: r,
        };
        for (final s in l) {
          final r = acik.remove(s.parca.id);
          if (r == null) continue;
          final k = mebKitabi(r.kitap);
          final notlar = k == null || s.tur != 'succeeded' || s.dur != 'end_turn' ? null : kitapNotlariCoz(k, s.metin);
          final deneme = r.deneme + 1;
          if (notlar != null) {
            await (_db.delete(_db.kitapNotlari)..where((n) => n.parca.equals(r.id))).go();
            for (final (i, n) in notlar.indexed) {
              await _db.into(_db.kitapNotlari).insert(KitapNotlariCompanion.insert(
                    id: '${r.id}-$i',
                    parca: r.id,
                    kitap: r.kitap,
                    sira: r.bas * 100 + i,
                    konu: n.konu,
                    ozet: n.ozet,
                    onkosul: Value(jsonEncode(n.onkosul)),
                    hata: Value(jsonEncode(n.hata)),
                    kavram: Value(jsonEncode(n.kavram)),
                    sayfa: Value(n.sayfa),
                  ));
            }
          }
          await (_db.update(_db.kitapParcalari)..where((p) => p.id.equals(r.id))).write(KitapParcalariCompanion(
            durum: Value(notlar != null ? 'bitti' : deneme >= enCokDeneme ? 'olmadi' : 'bekliyor'),
            deneme: Value(deneme),
            ayrilan: const Value(0),
            harcanan: Value(r.harcanan + s.tutar),
            zaman: Value(_simdi),
          ));
        }
        // Sonuç dosyasında olmayan parça: ücreti yok, bir hak gider.
        for (final r in acik.values) {
          await (_db.update(_db.kitapParcalari)..where((p) => p.id.equals(r.id)))
              .write(KitapParcalariCompanion(durum: Value(r.deneme + 1 >= enCokDeneme ? 'olmadi' : 'bekliyor'), deneme: Value(r.deneme + 1), ayrilan: const Value(0)));
        }
      });

  /// Claude'un sonucunu sakladığı süre (29 gün) geçtiyse sayfaları yeniden sıraya koyar; cevabı hiç
  /// görülmediği için ayrılan paranın tamamı harcanmış sayılır. Süre geçmediyse false.
  Future<bool> suresiGecti(String paket) async {
    final eski = _clock().subtract(const Duration(days: 29)).millisecondsSinceEpoch;
    final n = await _db.customUpdate(
      "UPDATE kitap_parcalari SET durum = 'bekliyor', harcanan = harcanan + ayrilan, ayrilan = 0 WHERE paket = ? AND durum = 'gonderildi' AND zaman < ?",
      variables: [Variable(paket), Variable(eski)],
      updates: {_db.kitapParcalari},
    );
    return n > 0;
  }

  /// Okunamayan sayfaları bir kez daha sıraya koyar (öğrenci isterse).
  Future<void> olmayanlariSirala() =>
      (_db.update(_db.kitapParcalari)..where((p) => p.durum.equals('olmadi'))).write(const KitapParcalariCompanion(durum: Value('bekliyor'), deneme: Value(enCokDeneme - 1)));

  OkumaHali _hal(List<KitapParcaRow> l) => OkumaHali(
        harcanan: l.fold(0, (t, r) => t + r.harcanan),
        ayrilan: l.fold(0, (t, r) => t + r.ayrilan),
        kitaplar: [
          for (final k in mebKitaplari)
            () {
              final p = [for (final r in l) if (r.kitap == k.no) r];
              int say(bool Function(KitapParcaRow) f) => p.where(f).length;
              final biten = [for (final r in p) if (r.durum == 'bitti') r];
              return KitapHali(
                k,
                parca: p.length,
                biten: biten.length,
                yolda: say((r) => r.durum == 'gonderildi' || r.durum == 'gonderiliyor'),
                olmayan: say((r) => r.durum == 'olmadi'),
                sayfa: p.isEmpty ? null : p.map((r) => r.son).reduce((a, b) => a > b ? a : b),
                okunanSayfa: biten.fold(0, (t, r) => t + r.son - r.bas + 1),
              );
            }(),
        ],
      );

  Future<OkumaHali> hal() async => _hal(await _db.select(_db.kitapParcalari).get());
  Stream<OkumaHali> izle() => _db.select(_db.kitapParcalari).watch().map(_hal);

  static List<String> _l(String j) {
    try {
      return [for (final x in jsonDecode(j) as List) if (x is String) x];
    } catch (_) {
      return const [];
    }
  }

  /// Bütün konu notları, kitap ve sayfa sırasıyla.
  Future<List<KitapNotu>> notlar() async => [
        for (final r in await (_db.select(_db.kitapNotlari)..orderBy([(n) => OrderingTerm.asc(n.kitap), (n) => OrderingTerm.asc(n.sira)])).get())
          if (mebKitabi(r.kitap) case final k?)
            KitapNotu(kitap: r.kitap, ders: k.ders, sinif: k.sinif, konu: r.konu, ozet: r.ozet, onkosul: _l(r.onkosul), hata: _l(r.hata), kavram: _l(r.kavram), sayfa: r.sayfa),
      ];

  Stream<int> notSayisi() => _db.customSelect('SELECT COUNT(*) n FROM kitap_notlari', readsFrom: {_db.kitapNotlari}).watchSingle().map((r) => r.read<int>('n'));

  /// Ücretsiz sayımda ölçülen sayfa başına token.
  Future<double?> olculen() async {
    final r = await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(_jetonAnahtari))).getSingleOrNull();
    return r == null ? null : double.tryParse(r.metaValue);
  }

  Future<void> olculenYaz(double j) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: _jetonAnahtari, metaValue: '$j'));
}
