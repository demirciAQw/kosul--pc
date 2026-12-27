import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_gunluk.dart';
import '../domain/konu_durumu.dart';
import '../domain/koc_zaman.dart';

GunlukNotu _n(KocGunlukRow r) => GunlukNotu(
      id: r.id,
      gun: r.gun,
      tur: GunlukTuru.coz(r.tur),
      metin: r.metin,
      kaynak: GunlukKaynagi.coz(r.kaynak),
      ders: r.ders,
      konu: r.konu,
      bagli: r.bagli,
    );

DateTime _t(Object? sn) => DateTime.fromMillisecondsSinceEpoch(((sn as num?) ?? 0).toInt() * 1000);
int _i(Object? v) => ((v as num?) ?? 0).toInt();

/// Koçun takvimi (`koc_gunluk`, deftere girer) ve konu durumunun verisi. Koçtan gizlenen soru
/// kartları hiçbir hesaba girmez.
class KocGunlukDeposu {
  KocGunlukDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  /// Aynı gün, ders, konu ve türde not varsa metni yenilenir (ikinci kez yazılmaz). Dönen: yeni mi.
  Future<bool> yaz({required String gun, String? ders, String? konu, required GunlukTuru tur, required String metin, required GunlukKaynagi kaynak, String? bagli}) async {
    final m = metin.trim();
    if (m.isEmpty) throw ArgumentError('not boş olamaz.');
    final kisa = m.length > gunlukEnUzun ? '${m.substring(0, gunlukEnUzun - 1)}…' : m;
    final t = _clock();
    for (final r in await (_db.select(_db.kocGunluk)..where((x) => x.gun.equals(gun))).get()) {
      final ayni = r.tur == tur.anahtar && dersKoku(r.ders ?? '') == dersKoku(ders ?? '') && (r.konu ?? '').toLowerCase() == (konu ?? '').toLowerCase();
      if (!ayni) continue;
      await (_db.update(_db.kocGunluk)..where((x) => x.id.equals(r.id))).write(KocGunlukCompanion(metin: Value(kisa), kaynak: Value(kaynak.anahtar), bagli: bagli == null ? const Value.absent() : Value(bagli), updatedAt: Value(t)));
      return false;
    }
    await _db.into(_db.kocGunluk).insert(KocGunlukCompanion.insert(
          id: _ids.next(),
          gun: gun,
          ders: Value(ders),
          konu: Value(konu),
          tur: Value(tur.anahtar),
          metin: kisa,
          kaynak: Value(kaynak.anahtar),
          bagli: Value(bagli),
          createdAt: t,
          updatedAt: t,
        ));
    return true;
  }

  /// Öğrenci düzeltir.
  Future<void> duzelt(String id, String metin) => (_db.update(_db.kocGunluk)..where((x) => x.id.equals(id)))
      .write(KocGunlukCompanion(metin: Value(metin.trim()), kaynak: Value(GunlukKaynagi.ogrenciDedi.anahtar), updatedAt: Value(_clock())));

  /// Yalnız öğrenci siler.
  Future<void> sil(String id) => (_db.delete(_db.kocGunluk)..where((x) => x.id.equals(id))).go();

  /// [bas] ve sonrası, yeniden eskiye. [kocIcin]: koçtan gizlenen mesajdan çıkan notlar gelmez.
  Future<List<GunlukNotu>> son({required String bas, bool kocIcin = false}) async {
    final gizli = !kocIcin
        ? const <String>{}
        : {for (final r in await _q("SELECT satir_id FROM koc_gizli WHERE tablo = 'koc_sohbet'")) 'mesaj:${r.data['satir_id']}'};
    return [
        for (final r in await (_db.select(_db.kocGunluk)
              ..where((x) => x.gun.isBiggerOrEqualValue(bas))
              ..orderBy([(x) => OrderingTerm.desc(x.gun), (x) => OrderingTerm.asc(x.createdAt)]))
            .get())
          if (!gizli.contains(r.bagli)) _n(r),
      ];
  }

  Future<List<QueryRow>> _q(String sql, [List<Variable> v = const []]) => _db.customSelect(sql, variables: v).get();

  static const _gizliDegil = "NOT EXISTS (SELECT 1 FROM koc_gizli g WHERE g.id = 'question_cards:' || c.id)";

  /// [bas]–[son] günlerinin satırları: koçun notları, okulda işlenenler, oturumlar.
  Future<Map<String, List<GunlukSatiri>>> aralik(DateTime bas, DateTime son, {bool kocIcin = false}) async {
    final out = <String, List<GunlukSatiri>>{};
    void ekle(String gun, GunlukSatiri s) => out.putIfAbsent(gun, () => []).add(s);
    final b = Variable.withInt(bas.millisecondsSinceEpoch ~/ 1000), e = Variable.withInt(son.millisecondsSinceEpoch ~/ 1000);
    for (final r in await _q('SELECT tarih, ders, konu, not_aldi FROM okulda_islenen WHERE tarih >= ? AND tarih < ? ORDER BY tarih, created_at', [b, e])) {
      ekle(gunMetni(_t(r.data['tarih'])), GunlukSatiri(ders: r.data['ders'] as String, baslik: 'Okulda: ${r.data['konu']}', kaynak: GunlukKaynagi.ogrenciDedi));
    }
    for (final r in await _q(
      'SELECT s.started_at, s.ended_at, i.label, i.subject, i.correct, i.wrong, i.blank FROM study_sessions s JOIN session_items i ON i.session_id = s.id '
      'WHERE s.ended_at IS NOT NULL AND s.started_at >= ? AND s.started_at < ? ORDER BY s.started_at, i.sort_order',
      [b, e],
    )) {
      final dk = (_i(r.data['ended_at']) - _i(r.data['started_at'])) ~/ 60;
      final sayi = r.data['correct'] == null ? '' : ', ${r.data['correct']} doğru ${_i(r.data['wrong'])} yanlış ${_i(r.data['blank'])} boş';
      ekle(gunMetni(_t(r.data['started_at'])), GunlukSatiri(ders: r.data['subject'] as String? ?? '', baslik: '${r.data['label']}', metin: 'oturum $dk dk$sayi', kaynak: GunlukKaynagi.olculdu));
    }
    final ilk = gunMetni(bas), bitis = gunMetni(son);
    for (final n in (await this.son(bas: ilk, kocIcin: kocIcin)).reversed) {
      if (n.gun.compareTo(bitis) >= 0) continue;
      ekle(n.gun, GunlukSatiri(ders: n.ders ?? '', baslik: '${n.tur == GunlukTuru.gun ? 'Günün notu' : n.tur.ad}${n.konu == null ? '' : ': ${n.konu}'}', metin: n.metin, kaynak: n.kaynak, notId: n.id));
    }
    return out;
  }

  /// Konu durumu için son 120 günün olayları.
  Future<List<KonuOlayi>> konuOlaylari(DateTime simdi, {int gun = 120}) async {
    final basT = simdi.subtract(Duration(days: gun));
    final b = Variable.withInt(basT.millisecondsSinceEpoch ~/ 1000);
    KonuOlayTuru? tur(String? a) => switch (a) {
          'yapti' => KonuOlayTuru.calisti,
          'zorlandi' => KonuOlayTuru.zorlandi,
          'duzeldi' => KonuOlayTuru.duzeldi,
          _ => null,
        };
    return [
      for (final r in await _q('SELECT tarih, ders, konu FROM okulda_islenen WHERE tarih >= ?', [b]))
        KonuOlayi(ders: r.data['ders'] as String, konu: r.data['konu'] as String, tur: KonuOlayTuru.islendi, zaman: _t(r.data['tarih'])),
      for (final r in await _q(
        'SELECT c.status, c.subject, COALESCE(c.topic_text, n.title) AS konu, c.created_at, c.mock_exam_id FROM question_cards c '
        'LEFT JOIN curriculum_nodes n ON n.id = c.meb_node_id WHERE c.created_at >= ? AND $_gizliDegil',
        [b],
      ))
        if (r.data['konu'] != null)
          KonuOlayi(
            ders: r.data['subject'] as String,
            konu: r.data['konu'] as String,
            tur: switch (r.data['status']) { 'wrong' => KonuOlayTuru.yanlis, 'blank' => KonuOlayTuru.bos, _ => KonuOlayTuru.dogru },
            zaman: _t(r.data['created_at']),
            deneme: r.data['mock_exam_id'] != null,
          ),
      for (final r in await _q(
        "SELECT s.started_at, i.subject, COALESCE(n.title, c.title, i.label) AS konu FROM study_sessions s JOIN session_items i ON i.session_id = s.id "
        'LEFT JOIN curriculum_nodes n ON n.id = i.meb_node_id LEFT JOIN content_nodes c ON c.id = i.content_node_id '
        'WHERE s.ended_at IS NOT NULL AND s.started_at >= ? AND i.subject IS NOT NULL',
        [b],
      ))
        KonuOlayi(ders: r.data['subject'] as String, konu: (r.data['konu'] as String).split('›').last, tur: KonuOlayTuru.calisti, zaman: _t(r.data['started_at'])),
      for (final n in await son(bas: gunMetni(basT), kocIcin: true))
        if (n.ders != null && n.konu != null)
          if (tur(n.tur.anahtar) case final t?) KonuOlayi(ders: n.ders!, konu: n.konu!, tur: t, zaman: DateTime.parse(n.gun).add(const Duration(hours: 12))),
    ];
  }

  /// Kitaplardaki testler, bağlı oldukları konuya (üst başlık) göre toplanmış.
  Future<List<KonuTestleri>> kitapTestleri() async {
    final satirlar = await _q(
      'SELECT b.title AS kitap, b.exam_type, b.subject, p.title AS konu, n.title AS test, COALESCE(n.page_start, p.page_start) AS sayfa, '
      'r.content_node_id AS cozuldu, r.correct, r.wrong, r.blank FROM content_nodes n JOIN content_nodes p ON p.id = n.parent_id JOIN books b ON b.id = n.book_id '
      'LEFT JOIN test_results r ON r.content_node_id = n.id '
      'WHERE NOT EXISTS (SELECT 1 FROM content_nodes x WHERE x.parent_id = n.id) ORDER BY b.created_at, p.sort_order, n.sort_order',
    );
    final gruplar = <(String, String), KonuTestleri>{};
    for (final r in satirlar) {
      final anahtar = (r.data['kitap'] as String, r.data['konu'] as String);
      final g = gruplar[anahtar];
      final cozuldu = r.data['cozuldu'] != null;
      gruplar[anahtar] = KonuTestleri(
        ders: '${r.data['exam_type']} ${r.data['subject']}',
        konu: anahtar.$2,
        kitap: anahtar.$1,
        toplam: (g?.toplam ?? 0) + 1,
        cozulen: (g?.cozulen ?? 0) + (cozuldu ? 1 : 0),
        yanlis: (g?.yanlis ?? 0) + _i(r.data['wrong']) + _i(r.data['blank']),
        dogru: (g?.dogru ?? 0) + _i(r.data['correct']),
        siradaki: g?.siradaki ?? (cozuldu ? null : r.data['test'] as String),
        sayfa: g?.siradaki != null ? g!.sayfa : (cozuldu ? null : r.data['sayfa'] as int?),
      );
    }
    return gruplar.values.toList();
  }

  Future<List<KonuDurumu>> konuDurumu(DateTime simdi) async => konuDurumlari(await konuOlaylari(simdi), await kitapTestleri(), simdi);
}
