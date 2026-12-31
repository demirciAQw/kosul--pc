import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../takvim/data/oturum_plani_deposu.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../domain/gun_cizelgesi.dart';
import '../domain/koc_cizelge.dart';
import '../domain/koc_tablo.dart';
import 'koc_gunluk_deposu.dart';
import 'koc_tablo_deposu.dart';

int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
DateTime _zaman(int sn) => DateTime.fromMillisecondsSinceEpoch(sn * 1000);

/// Günlük çizelge: saatli bloklar (`koc_cizelge`, yerel), okulda işlenenler (`okulda_islenen`,
/// senkron, deftere girer) ve takip soruları (`koc_takipler`, yerel). [gun] hepsini öbür kayıtlarla
/// birleştirir. Koç SİLMEZ; bloğu düzeltir ya da yenisini yazar. Yalnız öğrenci siler.
class KocCizelgeDeposu {
  KocCizelgeDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;

  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  // --- Çizelge ---

  Future<String> cizelgeEkle({
    required DateTime baslangic,
    DateTime? bitis,
    required CizelgeTuru tur,
    String aciklama = '',
    String? ders,
    required CizelgeKaynagi kaynak,
    int guven = 2,
    bool yinelemeyiAtla = true,
  }) async {
    if (bitis != null && bitis.isBefore(baslangic)) throw ArgumentError('bitis baslangictan önce olamaz.');
    // Yeniden yazılan cevap aynı bloğu ikinci kez eklemez (eskisi aynen durur).
    final ayni = !yinelemeyiAtla ? null : await (_db.select(_db.kocCizelge)
          ..where((c) => c.baslangic.equals(_sn(baslangic)) & c.tur.equals(tur.anahtar) & c.kaynak.equals(kaynak.anahtar) & (bitis == null ? c.bitis.isNull() : c.bitis.equals(_sn(bitis))))
          ..limit(1))
        .getSingleOrNull();
    if (ayni != null) return ayni.id;
    final id = _ids.next();
    await _db.into(_db.kocCizelge).insert(KocCizelgeCompanion.insert(
          id: id,
          baslangic: _sn(baslangic),
          bitis: Value(bitis == null ? null : _sn(bitis)),
          tur: tur.anahtar,
          aciklama: Value(aciklama),
          ders: Value(ders),
          kaynak: Value(kaynak.anahtar),
          guven: Value(guven.clamp(1, 3)),
          createdAt: _sn(_clock()),
        ));
    return id;
  }

  /// Yalnız verilen alanları değiştirir. Bitiş başlangıçtan önceye düşemez.
  Future<bool> cizelgeDuzelt(String id, {DateTime? baslangic, DateTime? bitis, int? guven, String? aciklama}) async {
    final eski = await (_db.select(_db.kocCizelge)..where((c) => c.id.equals(id))).getSingleOrNull();
    if (eski == null) return false;
    final son = bitis == null ? eski.bitis : _sn(bitis);
    if (son != null && son < (baslangic == null ? eski.baslangic : _sn(baslangic))) throw ArgumentError('bitis baslangictan önce olamaz.');
    final n = await (_db.update(_db.kocCizelge)..where((c) => c.id.equals(id))).write(KocCizelgeCompanion(
      baslangic: baslangic == null ? const Value.absent() : Value(_sn(baslangic)),
      bitis: bitis == null ? const Value.absent() : Value(_sn(bitis)),
      guven: guven == null ? const Value.absent() : Value(guven.clamp(1, 3)),
      aciklama: aciklama == null ? const Value.absent() : Value(aciklama),
    ));
    return n > 0;
  }

  /// Öğrencinin düzelttiği hâli eskisinin yerine geçer ve onun sözü sayılır.
  Future<void> cizelgeYerineYaz(String id, {required DateTime baslangic, DateTime? bitis, required CizelgeTuru tur, String aciklama = '', String? ders}) =>
      (_db.update(_db.kocCizelge)..where((c) => c.id.equals(id))).write(KocCizelgeCompanion(
        baslangic: Value(_sn(baslangic)),
        bitis: Value(bitis == null ? null : _sn(bitis)),
        tur: Value(tur.anahtar),
        aciklama: Value(aciklama),
        ders: Value(ders),
        kaynak: Value(CizelgeKaynagi.elle.anahtar),
      ));

  Future<CizelgeKaynagi?> blokKaynagi(String id) async {
    final r = await (_db.select(_db.kocCizelge)..where((c) => c.id.equals(id))).getSingleOrNull();
    return r == null ? null : CizelgeKaynagi.coz(r.kaynak);
  }

  /// Yalnız öğrenci siler.
  Future<void> cizelgeSil(String id) => (_db.delete(_db.kocCizelge)..where((c) => c.id.equals(id))).go();

  /// [bas]–[son] aralığına değen bloklar, başlangıca göre.
  Future<List<CizelgeKaydi>> cizelge(DateTime bas, DateTime son) async {
    final q = _db.select(_db.kocCizelge)
      ..where((c) => c.baslangic.isSmallerOrEqualValue(_sn(son)) & (c.bitis.isNull() & c.baslangic.isBiggerOrEqualValue(_sn(bas)) | c.bitis.isBiggerOrEqualValue(_sn(bas))))
      ..orderBy([(c) => OrderingTerm.asc(c.baslangic)]);
    return [
      for (final r in await q.get())
        CizelgeKaydi(
          id: r.id,
          baslangic: _zaman(r.baslangic),
          bitis: r.bitis == null ? null : _zaman(r.bitis!),
          tur: CizelgeTuru.coz(r.tur),
          aciklama: r.aciklama,
          ders: r.ders,
          kaynak: CizelgeKaynagi.coz(r.kaynak),
          guven: r.guven,
        ),
    ];
  }

  /// Uygulamanın kendi kayıtlarını çizelgeye kaynağıyla yazar: biten çalışma oturumları
  /// (`oturum`, güçlü) ve ölçülen ekran süresi (`ekran`, güçlü; 5 dakikadan az olan yazılmaz).
  /// Kimlik kaynaktan türer (`oturum:<id>`, `ekran:<id>`): tekrar okununca kopya olmaz, kaynak
  /// değiştiyse (ör. ölçüm yenilendi) satır güncellenir. Koçun kendi yazdıkları bunlara dokunmaz;
  /// böylece öğrencinin sözüyle kaydedilen arasındaki çelişki özette görünür. [bas]'tan sonra biteni okur.
  Future<int> kayitlardanDoldur({required DateTime bas}) async {
    final basSn = _sn(bas);
    final simdiSn = _sn(_clock());
    var n = 0;
    final oturumlar = await _db.customSelect(
      'SELECT s.id, s.started_at, s.ended_at, '
      '(SELECT group_concat(DISTINCT COALESCE(i.subject, i.label)) FROM session_items i WHERE i.session_id = s.id) AS dersler, '
      '(SELECT group_concat(i.label, \', \') FROM session_items i WHERE i.session_id = s.id) AS bolumler '
      'FROM study_sessions s WHERE s.ended_at IS NOT NULL AND s.ended_at >= ?',
      variables: [Variable<int>(basSn)],
    ).get();
    for (final r in oturumlar) {
      final b = r.read<int>('started_at');
      final e = r.read<int>('ended_at');
      if (e <= b) continue;
      final dersler = (r.readNullable<String>('dersler') ?? '').split(',').where((d) => d.trim().isNotEmpty).toList();
      final bolumler = r.readNullable<String>('bolumler') ?? '';
      await _db.into(_db.kocCizelge).insertOnConflictUpdate(KocCizelgeCompanion.insert(
            id: 'oturum:${r.read<String>('id')}',
            baslangic: b,
            bitis: Value(e),
            tur: CizelgeTuru.calisma.anahtar,
            aciklama: Value(bolumler.isEmpty ? 'Uygulamadaki oturum' : 'Uygulamadaki oturum: ${bolumler.length > 120 ? '${bolumler.substring(0, 120)}…' : bolumler}'),
            ders: Value(dersler.length == 1 ? dersler.single.trim() : null),
            kaynak: Value(CizelgeKaynagi.oturum.anahtar),
            guven: const Value(3),
            createdAt: simdiSn,
          ));
      n++;
    }
    final ekran = await _db.customSelect(
      "SELECT id, baslangic, bitis, toplam_dk, uygulamalar, baglam FROM ekran_suresi WHERE bitis >= ? AND toplam_dk >= 5 AND baglam != 'gun'",
      variables: [Variable<int>(basSn)],
    ).get();
    for (final r in ekran) {
      final b = r.read<int>('baslangic');
      final e = r.read<int>('bitis');
      if (e <= b) continue;
      final baglam = switch (r.read<String>('baglam')) {
        'etut' => 'etütte',
        'oturum' => 'oturum sırasında',
        _ => '',
      };
      await _db.into(_db.kocCizelge).insertOnConflictUpdate(KocCizelgeCompanion.insert(
            id: 'ekran:${r.read<String>('id')}',
            baslangic: b,
            bitis: Value(e),
            tur: CizelgeTuru.telefon.anahtar,
            aciklama: Value('${baglam.isEmpty ? '' : '$baglam '}${r.read<int>('toplam_dk')} dk ön planda${_uygulamalar(r.read<String>('uygulamalar'))}'),
            kaynak: Value(CizelgeKaynagi.ekran.anahtar),
            guven: const Value(3),
            createdAt: simdiSn,
          ));
      n++;
    }
    return n;
  }

  /// En çok kullanılan üç uygulama: " (YouTube 20 dk, …)".
  static String _uygulamalar(String json) {
    try {
      final l = jsonDecode(json);
      if (l is! List) return '';
      final s = [
        for (final u in l)
          if (u is Map && u['ad'] is String && u['dk'] is num) (u['ad'] as String, (u['dk'] as num).toInt()),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      if (s.isEmpty) return '';
      return ' (${s.take(3).map((u) => '${u.$1} ${u.$2} dk').join(', ')})';
    } on FormatException {
      return '';
    }
  }

  // --- Okulda işlenenler ---

  Future<String> okulEkle({required DateTime tarih, required String ders, required String konu, bool? notAldi, String kaynak = 'koc', bool dyk = false, int? basDk, int? bitDk}) async {
    final id = _ids.next();
    final now = _clock();
    await _db.into(_db.okuldaIslenen).insert(OkuldaIslenenCompanion.insert(
          id: id,
          tarih: DateTime(tarih.year, tarih.month, tarih.day),
          ders: ders,
          konu: konu,
          notAldi: Value(notAldi),
          kaynak: Value(kaynak),
          yer: Value(dyk ? 'dyk' : 'okul'),
          basDk: Value(basDk),
          bitDk: Value(bitDk),
          createdAt: now,
          updatedAt: now,
        ));
    return id;
  }

  Future<bool> okulGuncelle(String id, {String? konu, bool? notAldi, String? notId, int? basDk, int? bitDk}) async {
    final n = await (_db.update(_db.okuldaIslenen)..where((o) => o.id.equals(id))).write(OkuldaIslenenCompanion(
      konu: konu == null ? const Value.absent() : Value(konu),
      basDk: basDk == null ? const Value.absent() : Value(basDk),
      bitDk: bitDk == null ? const Value.absent() : Value(bitDk),
      notAldi: notAldi == null ? const Value.absent() : Value(notAldi),
      notId: notId == null ? const Value.absent() : Value(notId),
      updatedAt: Value(_clock()),
    ));
    return n > 0;
  }

  /// Öğrencinin düzelttiği hâli: saat boş bırakılabilir, not bilgisi yerinde kalır.
  Future<void> okulYerineYaz(String id, {required String ders, required String konu, required bool dyk, int? basDk, int? bitDk}) =>
      (_db.update(_db.okuldaIslenen)..where((o) => o.id.equals(id))).write(OkuldaIslenenCompanion(
        ders: Value(ders),
        konu: Value(konu),
        yer: Value(dyk ? 'dyk' : 'okul'),
        basDk: Value(basDk),
        bitDk: Value(bitDk),
        updatedAt: Value(_clock()),
      ));

  /// Yalnız öğrenci siler.
  Future<void> okulSil(String id) => (_db.delete(_db.okuldaIslenen)..where((o) => o.id.equals(id))).go();

  Future<List<OkulKaydi>> okul({required DateTime bas}) async {
    final q = _db.select(_db.okuldaIslenen)
      ..where((o) => o.tarih.isBiggerOrEqualValue(DateTime(bas.year, bas.month, bas.day)))
      ..orderBy([(o) => OrderingTerm.asc(o.tarih), (o) => OrderingTerm.asc(o.createdAt)]);
    return [
      for (final r in await q.get()) OkulKaydi(id: r.id, tarih: r.tarih, ders: r.ders, konu: r.konu, notAldi: r.notAldi, notId: r.notId, dyk: r.yer == 'dyk', basDk: r.basDk, bitDk: r.bitDk),
    ];
  }

  /// [gun] gününün çizelgesi: bütün kaynaklar, saat sırasıyla. [kocIcin]: koçtan gizlenen mesajdan çıkan not
  /// ve satırlar gelmez, gizli ders notunun varlığı söylenmez.
  Future<List<CizelgeSatiri>> gun(DateTime gun, {bool kocIcin = false}) async {
    final bas = DateTime(gun.year, gun.month, gun.day), son = DateTime(gun.year, gun.month, gun.day + 1), g = gunAnahtariYaz(bas);
    final takvim = await TakvimDeposu(_db).hepsi();
    final gizliNotlar = !kocIcin
        ? const <String>{}
        : {for (final r in await _db.customSelect("SELECT satir_id FROM koc_gizli WHERE tablo = 'study_notes'").get()) r.read<String>('satir_id')};
    final bos = hazirTablolar.firstWhere((t) => t.id == tabloBos);
    return gunCizelgesi(
      gun: bas,
      simdi: _clock(),
      takvim: takvim,
      okul: [
        for (final o in await okul(bas: bas))
          if (o.tarih.isBefore(son)) gizliNotlar.contains(o.notId) ? o.notsuz() : o,
      ],
      calismalar: _calismalar(takvim, [for (final p in await OturumPlaniDeposu(_db).hepsi(bas: g)) if (p.gun == g) p], bas),
      oturumlar: await _oturumlar(bas, son),
      kanitlar: {
        for (final r in await _db.customSelect("SELECT anahtar, sonuc FROM koc_takipler WHERE olay = 'kanit' AND sonuc IS NOT NULL AND anahtar IS NOT NULL").get())
          r.read<String>('anahtar'): r.read<String>('sonuc'),
      },
      bloklar: await cizelge(bas, son),
      notlar: [for (final n in await KocGunlukDeposu(_db, clock: _clock).son(bas: g, kocIcin: kocIcin)) if (n.gun == g) n],
      bosZaman: [
        for (final s in await KocTabloDeposu(_db, clock: _clock).satirlar(bos, bas: g, bit: g, kocIcin: kocIcin))
          if (s.id.isNotEmpty) BosZamanSatiri(id: s.id, ne: s.degerler['Ne'] ?? '', sure: s.degerler['Süre'] ?? '', etiketler: s.etiketler),
      ],
    );
  }

  /// Geçmiş günde kaydın kendi saati geçerlidir: takvim sonradan değişse de o gün yapılan kaybolmaz.
  List<CalismaSaati> _calismalar(List<TakvimKalemi> takvim, List<OturumPlani> planlar, DateTime gun) {
    final simdi = _clock();
    final l = calismaSaatleri(takvim, planlar, gun);
    if (!gun.isBefore(DateTime(simdi.year, simdi.month, simdi.day))) return l;
    final bilinen = {for (final c in l) c.plan?.id};
    CalismaSaati kendi(OturumPlani p, String baslik) {
      final bit = p.bitisDk <= p.baslangicDk ? p.bitisDk + 1440 : p.bitisDk;
      return CalismaSaati(bas: DateTime(gun.year, gun.month, gun.day, 0, p.baslangicDk), bit: DateTime(gun.year, gun.month, gun.day, 0, bit), baslik: baslik, takvimId: p.takvimId, plan: p);
    }

    return [
      for (final c in l) c.plan == null ? c : kendi(c.plan!, c.baslik),
      for (final p in planlar) if (!bilinen.contains(p.id)) kendi(p, 'Etüt'),
    ];
  }

  Future<List<BitenOturum>> _oturumlar(DateTime bas, DateTime son) async {
    final out = <String, BitenOturum>{};
    for (final r in await _db.customSelect(
      'SELECT s.id, s.started_at, s.ended_at, i.label, i.subject, i.correct, i.wrong, i.blank '
      'FROM study_sessions s LEFT JOIN session_items i ON i.session_id = s.id '
      'WHERE s.ended_at IS NOT NULL AND s.ended_at > ? AND s.started_at < ? ORDER BY s.started_at, s.id, i.sort_order',
      variables: [Variable<int>(_sn(bas)), Variable<int>(_sn(son))],
    ).get()) {
      final o = out.putIfAbsent(r.read<String>('id'), () => BitenOturum(id: r.read<String>('id'), bas: _zaman(r.read<int>('started_at')), bit: _zaman(r.read<int>('ended_at')), dersler: {}, bolumler: []));
      final ders = r.readNullable<String>('subject'), ad = r.readNullable<String>('label');
      if (ders != null && ders.isNotEmpty) o.dersler.add(ders);
      if (ad == null) continue;
      final d = r.readNullable<int>('correct');
      o.bolumler.add('$ad${d == null ? '' : ', $d doğru ${r.readNullable<int>('wrong') ?? 0} yanlış ${r.readNullable<int>('blank') ?? 0} boş'}');
    }
    return out.values.toList();
  }

  // --- Takipler ---

  Future<String> takipEkle({required String soru, required DateTime sorulacak, String neden = ''}) async {
    // Aynı açık soru ikinci kez konmaz.
    final ayni = await (_db.select(_db.kocTakipler)..where((t) => t.durum.equals('acik') & t.soru.equals(soru))..limit(1)).getSingleOrNull();
    if (ayni != null) return ayni.id;
    final id = _ids.next();
    await _db.into(_db.kocTakipler).insert(KocTakiplerCompanion.insert(
          id: id,
          soru: soru,
          neden: Value(neden),
          sorulacak: _sn(sorulacak),
          createdAt: _sn(_clock()),
        ));
    return id;
  }

  /// Takibi kapatır (cevap alındı ya da gereksizleşti); sorulmuş ve cevaplanmış olabilir. Satır silinmez.
  Future<bool> takipKapat(String id, {String? sonuc}) async {
    final n = await (_db.update(_db.kocTakipler)..where((t) => t.id.equals(id) & t.durum.equals('kapandi').not())).write(KocTakiplerCompanion(
      durum: const Value('kapandi'),
      sonuc: Value(sonuc),
      kapandiAt: Value(_sn(_clock())),
    ));
    return n > 0;
  }

  /// Soru yine geçiştirildi: sayacı artırır, yeni saate erteler (yeniden sorulur).
  Future<bool> takipErtele(String id, DateTime sorulacak) async {
    final n = await _db.customUpdate(
      "UPDATE koc_takipler SET sayac = sayac + 1, sorulacak = ?, durum = 'acik', sonuc = NULL, kapandi_at = NULL WHERE id = ? AND durum != 'kapandi'",
      variables: [Variable<int>(_sn(sorulacak)), Variable<String>(id)],
      updates: {_db.kocTakipler},
    );
    return n > 0;
  }

  Future<List<KocTakip>> acikTakipler() async {
    final q = _db.select(_db.kocTakipler)
      ..where((t) => t.durum.equals('acik'))
      ..orderBy([(t) => OrderingTerm.asc(t.sorulacak)]);
    return [
      for (final r in await q.get()) KocTakip(id: r.id, soru: r.soru, neden: r.neden, sorulacak: _zaman(r.sorulacak), sayac: r.sayac),
    ];
  }
}
