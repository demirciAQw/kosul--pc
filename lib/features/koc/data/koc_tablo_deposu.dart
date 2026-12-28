import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/text/turkish_text.dart';
import '../../../core/utils/id_generator.dart';
import '../../ekran/data/ekran_suresi_deposu.dart';
import '../../ekran/domain/ekran_suresi.dart' show ekranSureMetni;
import '../../saglik/data/saglik_deposu.dart';
import '../../saglik/domain/saglik.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../domain/koc_tablo.dart';

/// Koçun tabloları (`koc_tablolar`, `koc_tablo_satirlari`; deftere girer). Uyku, okul ve DYK/etüt
/// tabloları burada SAKLANMAZ: `saglik_gunluk`, `okulda_islenen` ve `oturum_planlari`ndan okunur.
class KocTabloDeposu {
  KocTabloDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static KocTablo _t(KocTabloRow r) => KocTablo(id: r.id, ad: r.ad, aciklama: r.aciklama, sutunlar: sutunJsonCoz(r.sutunlar), kaynak: r.kaynak, arsiv: r.durum == 'arsiv');

  static TabloSatiri _s(KocTabloSatiriRow r) => TabloSatiri(id: r.id, gun: r.gun, degerler: _harita(r.degerler), kaynak: r.kaynak, etiketler: _liste(r.etiketler));

  static Map<String, String> _harita(String s) {
    try {
      final j = jsonDecode(s);
      return {if (j is Map) for (final e in j.entries) '${e.key}': '${e.value}'};
    } on FormatException {
      return const {};
    }
  }

  static List<String> _liste(String s) {
    try {
      final j = jsonDecode(s);
      return [if (j is List) ...j.whereType<String>()];
    } on FormatException {
      return const [];
    }
  }

  SimpleSelectStatement<$KocTablolarTable, KocTabloRow> _tablolar() => _db.select(_db.kocTablolar)..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);

  /// Hazır tablolar ve ardından açılanlar.
  Future<List<KocTablo>> hepsi() async => [...hazirTablolar, for (final r in await _tablolar().get()) _t(r)];
  Stream<List<KocTablo>> izle() => _tablolar().watch().map((l) => [...hazirTablolar, for (final r in l) _t(r)]);

  /// Kimliği ya da adıyla. Aynı adlıdan açık olan önce gelir.
  Future<KocTablo?> bul(String idYaDaAd) async {
    final l = await hepsi();
    final n = normalizeTr(idYaDaAd);
    final adiyla = [for (final t in l) if (normalizeTr(t.ad) == n) t];
    return l.where((t) => t.id == idYaDaAd).firstOrNull ?? adiyla.where((t) => !t.arsiv).firstOrNull ?? adiyla.firstOrNull;
  }

  static String _ad(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty || t.length > tabloEnUzunAd) throw ArgumentError('Tablo adı 1-$tabloEnUzunAd harf olmalı.');
    return t;
  }

  /// Aynı adlı açık tablo varsa onun kimliğini döner: yeniden denenen tur ikinci tabloyu açmaz.
  Future<String> kur({required String ad, required List<KocSutun> sutunlar, String aciklama = '', String kaynak = 'koc'}) async {
    final temiz = _ad(ad);
    final l = await hepsi();
    final ayni = l.where((t) => !t.arsiv && normalizeTr(t.ad) == normalizeTr(temiz)).firstOrNull;
    if (ayni != null) return ayni.id;
    if (l.where((t) => !t.hazir && !t.arsiv).length >= tabloEnCokTablo) throw ArgumentError('En çok $tabloEnCokTablo tablo olur; önce birini arşivle.');
    if (sutunlar.isEmpty) throw ArgumentError('En az bir sütun gerekli.');
    final t = _clock(), id = _ids.next();
    await _db.into(_db.kocTablolar).insert(KocTablolarCompanion.insert(id: id, ad: temiz, aciklama: Value(aciklama.trim()), sutunlar: sutunJson(sutunlar), kaynak: Value(kaynak), createdAt: t, updatedAt: t));
    return id;
  }

  /// [yeniSutunlar] var olanların ardına eklenir: eski satırların sütunu kaybolmaz.
  Future<void> guncelle(String id, {String? ad, String? aciklama, List<KocSutun>? yeniSutunlar, bool? arsiv}) => _db.transaction(() async {
        final t = (await hepsi()).where((x) => x.id == id).firstOrNull;
        if (t == null || t.hazir) throw ArgumentError('Bu tablo değiştirilemez.');
        final eklenen = [for (final s in yeniSutunlar ?? const <KocSutun>[]) if (t.sutun(s.ad) == null) s];
        if (t.sutunlar.length + eklenen.length > tabloEnCokSutun) throw ArgumentError('En çok $tabloEnCokSutun sütun.');
        await (_db.update(_db.kocTablolar)..where((x) => x.id.equals(id))).write(KocTablolarCompanion(
          ad: ad == null ? const Value.absent() : Value(_ad(ad)),
          aciklama: aciklama == null ? const Value.absent() : Value(aciklama.trim()),
          sutunlar: eklenen.isEmpty ? const Value.absent() : Value(sutunJson([...t.sutunlar, ...eklenen])),
          durum: arsiv == null ? const Value.absent() : Value(arsiv ? 'arsiv' : 'acik'),
          updatedAt: Value(_clock()),
        ));
      });

  /// Yalnız öğrenci siler: tablo, satırları ve tabloya yazan görevler birlikte gider.
  Future<void> sil(String id) => _db.transaction(() async {
        await (_db.delete(_db.kocTabloSatirlari)..where((x) => x.tabloId.equals(id))).go();
        await (_db.delete(_db.kocGorevler)..where((x) => x.tabloId.equals(id) & x.id.like('gorev-%').not())).go();
        await (_db.delete(_db.kocTablolar)..where((x) => x.id.equals(id))).go();
      });

  /// Bu tabloya satır doğrudan yazılabilir mi (uyku, okul, DYK ve etüt kendi kayıtlarından okunur).
  static bool yazilabilir(KocTablo t) => !const {tabloUyku, tabloOkul, tabloDyk}.contains(t.id);

  /// Satır yazar. [id] verilirse o satırın yalnız verilen sütunları değişir ([tamami]: hepsi yerine
  /// geçer). Koç aynı mesajdan aynı satırı ikinci kez yazamaz; [tekrarsiz]: o günün aynı satırı hiç yinelenmez.
  Future<({String id, bool yeni})> satirYaz(KocTablo t, {String? id, required String gun, required Map<String, String> degerler, List<String>? etiketler, String kaynak = 'ogrenci_dedi', String? mesajId, bool tamami = false, bool tekrarsiz = false}) =>
      _db.transaction(() async {
        if (!yazilabilir(t)) throw ArgumentError('"${t.ad}" tablosu kendi kayıtlarından dolar.');
        final simdi = _clock();
        if (id != null) {
          final eski = await (_db.select(_db.kocTabloSatirlari)..where((x) => x.id.equals(id) & x.tabloId.equals(t.id))).getSingleOrNull();
          if (eski == null) throw ArgumentError('Satır bulunamadı: $id');
          await (_db.update(_db.kocTabloSatirlari)..where((x) => x.id.equals(id))).write(KocTabloSatirlariCompanion(
            gun: Value(gun),
            degerler: Value(jsonEncode({if (!tamami) ..._harita(eski.degerler), ...degerler})),
            etiketler: etiketler == null ? const Value.absent() : Value(jsonEncode(etiketler)),
            kaynak: Value(kaynak),
            mesajId: mesajId == null ? const Value.absent() : Value(mesajId),
            updatedAt: Value(simdi),
          ));
          return (id: id, yeni: false);
        }
        if (degerler.isEmpty) throw ArgumentError('Satırda en az bir değer olmalı.');
        for (final r in await (_db.select(_db.kocTabloSatirlari)..where((x) => x.tabloId.equals(t.id) & x.gun.equals(gun))).get()) {
          if (!tekrarsiz && (mesajId == null || r.mesajId != mesajId)) continue;
          final m = _harita(r.degerler);
          if (m.length == degerler.length && m.entries.every((e) => normalizeTr(degerler[e.key] ?? '') == normalizeTr(e.value))) return (id: r.id, yeni: false);
        }
        final yeni = _ids.next();
        await _db.into(_db.kocTabloSatirlari).insert(KocTabloSatirlariCompanion.insert(
              id: yeni,
              tabloId: t.id,
              gun: gun,
              degerler: Value(jsonEncode(degerler)),
              etiketler: Value(jsonEncode(etiketler ?? const [])),
              kaynak: Value(kaynak),
              mesajId: Value(mesajId),
              createdAt: simdi,
              updatedAt: simdi,
            ));
        return (id: yeni, yeni: true);
      });

  /// Yalnız öğrenci siler.
  Future<void> satirSil(String id) => (_db.delete(_db.kocTabloSatirlari)..where((x) => x.id.equals(id))).go();

  /// [bas]–[bit] (YYYY-AA-GG, dahil) satırları, yeniden eskiye. [kocIcin]: koçtan gizlenen mesajdan
  /// çıkan satır ve paylaşılmayan uyku gelmez.
  Future<List<TabloSatiri>> satirlar(KocTablo t, {required String bas, required String bit, bool kocIcin = false, String? etiket}) async {
    final l = switch (t.id) {
      tabloUyku => await _uyku(bas, bit, kocIcin),
      tabloOkul => await _islenen('okul', bas, bit),
      tabloDyk => await _dykEtut(bas, bit),
      _ => await _genel(t, bas, bit, kocIcin),
    };
    return etiket == null ? l : [for (final s in l) if (s.etiketler.contains(etiket.toLowerCase())) s];
  }

  Future<List<TabloSatiri>> _genel(KocTablo t, String bas, String bit, bool kocIcin) async {
    final gizli = !kocIcin
        ? const <String>{}
        : {for (final r in await _db.customSelect("SELECT satir_id FROM koc_gizli WHERE tablo = 'koc_sohbet'").get()) r.read<String>('satir_id')};
    final l = [
      for (final r in await (_db.select(_db.kocTabloSatirlari)
            ..where((x) => x.tabloId.equals(t.id) & x.gun.isBiggerOrEqualValue(bas) & x.gun.isSmallerOrEqualValue(bit))
            ..orderBy([(x) => OrderingTerm.desc(x.gun), (x) => OrderingTerm.asc(x.createdAt)]))
          .get())
        if (r.mesajId == null || !gizli.contains(r.mesajId)) _s(r),
    ];
    return t.id == tabloBos ? _telefonla(l, bas, bit) : l;
  }

  /// Boş zaman satırlarının yanına o günün telefon ölçümü. Hiç yazılmamış ama ölçülmüş gün de görünür.
  Future<List<TabloSatiri>> _telefonla(List<TabloSatiri> l, String bas, String bit) async {
    final olcum = {
      for (final o in await EkranSuresiDeposu(_db).son(baslangic: DateTime.parse(bas)))
        if (o.baglam == 'gun' && gunAnahtariYaz(o.bas).compareTo(bit) <= 0)
          gunAnahtariYaz(o.bas): '${ekranSureMetni(o.toplamDk)}${o.uygulamalar.isEmpty ? '' : ': ${o.uygulamalar.take(3).map((u) => '${u.ad} ${ekranSureMetni(u.dk)}').join(', ')}'}',
    };
    final yazilan = <String>{};
    final out = [
      for (final s in l)
        // Ölçüm günün ilk satırında bir kez görünür.
        olcum[s.gun] != null && yazilan.add(s.gun) ? TabloSatiri(id: s.id, gun: s.gun, degerler: {...s.degerler, telefonSutunu: olcum[s.gun]!}, kaynak: s.kaynak, etiketler: s.etiketler) : s,
      for (final e in olcum.entries)
        if (!l.any((s) => s.gun == e.key)) TabloSatiri(id: '', gun: e.key, degerler: {telefonSutunu: e.value}, kaynak: 'olculdu'),
    ];
    return _sirala(out);
  }

  static List<TabloSatiri> _sirala(List<TabloSatiri> l) {
    final s = l.indexed.toList()
      ..sort((a, b) {
        final g = b.$2.gun.compareTo(a.$2.gun);
        return g != 0 ? g : a.$1.compareTo(b.$1);
      });
    return [for (final (_, x) in s) x];
  }

  Future<List<TabloSatiri>> _uyku(String bas, String bit, bool kocIcin) async {
    final depo = SaglikDeposu(_db, clock: _clock);
    final gun = DateTime(_clock().year, _clock().month, _clock().day).difference(DateTime.parse(bas)).inDays + 2;
    final hepsi = await depo.son(gun: gun < 1 ? 1 : gun);
    final ayar = await depo.ayarOku();
    String? saat(DateTime? t) => t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return [
      for (final s in saglikSec(kocIcin ? kocaGidenSaglik(hepsi, ayar) : hepsi))
        if (s.uyku case final u? when s.gun.compareTo(bas) >= 0 && s.gun.compareTo(bit) <= 0)
          TabloSatiri(
            id: '',
            gun: s.gun,
            degerler: {
              'Süre': sureYaz(u.uykuDk!),
              if (s.verim != null) 'Verim': '${s.verim}',
              if (saat(u.uykuBas) case final b?) 'Yattı': b,
              if (saat(u.uykuBit) case final b?) 'Kalktı': b,
            },
            kaynak: u.kaynak,
          ),
    ];
  }

  Future<List<TabloSatiri>> _islenen(String yer, String bas, String bit) async {
    final b = DateTime.parse(bas), e = DateTime.parse(bit);
    return [
      for (final r in await (_db.select(_db.okuldaIslenen)
            ..where((x) => x.yer.equals(yer) & x.tarih.isBiggerOrEqualValue(b) & x.tarih.isSmallerThanValue(DateTime(e.year, e.month, e.day + 1)))
            ..orderBy([(x) => OrderingTerm.desc(x.tarih), (x) => OrderingTerm.asc(x.createdAt)]))
          .get())
        TabloSatiri(
          id: 'okul:${r.id}',
          gun: gunAnahtariYaz(r.tarih),
          degerler: yer == 'okul' ? {'Ders': r.ders, 'Konu': r.konu} : {'Ders': 'DYK ${r.ders}', 'Ne': r.konu},
          kaynak: r.kaynak == 'cikarim' ? 'cikarim' : 'ogrenci_dedi',
        ),
    ];
  }

  Future<List<TabloSatiri>> _dykEtut(String bas, String bit) async {
    final b = DateTime.parse(bas), e = DateTime.parse(bit), simdi = _clock();
    final saatler = calismaSaatleri(await TakvimDeposu(_db).hepsi(), await OturumPlaniDeposu(_db).hepsi(bas: bas), b, gunSayisi: e.difference(b).inDays + 1);
    return _sirala([
      ...await _islenen('dyk', bas, bit),
      for (final c in saatler)
        if (c.plan != null && !c.bit.isAfter(simdi) && (c.durum != PlanDurumu.planli || c.ne.isNotEmpty))
          TabloSatiri(
            id: '',
            gun: c.gun,
            degerler: {
              'Ders': c.plan!.ders ?? c.baslik,
              if (c.ne.isNotEmpty) 'Ne': c.ne,
              'Sonuç': [c.durum == PlanDurumu.planli ? 'sorulmadı' : c.durum.ad, if ((c.plan!.sonuc ?? '').isNotEmpty) c.plan!.sonuc!].join(': '),
            },
          ),
    ]);
  }

  /// Koça giden dizin: açık tablolar, satır sayısı ve son günü. Koçtan gizlenen mesajın satırı sayılmaz.
  /// Hazır tabloların sayısı yazılmaz.
  Future<List<({KocTablo tablo, int adet, String? son})>> dizin() async {
    final sayi = {
      for (final r in await _db.customSelect("SELECT tablo_id, COUNT(*) AS n, MAX(gun) AS son FROM koc_tablo_satirlari WHERE mesaj_id IS NULL OR mesaj_id NOT IN (SELECT satir_id FROM koc_gizli WHERE tablo = 'koc_sohbet') GROUP BY tablo_id").get())
        r.read<String>('tablo_id'): (r.read<int>('n'), r.readNullable<String>('son')),
    };
    return [for (final t in await hepsi()) if (!t.arsiv) (tablo: t, adet: sayi[t.id]?.$1 ?? 0, son: sayi[t.id]?.$2)];
  }
}
