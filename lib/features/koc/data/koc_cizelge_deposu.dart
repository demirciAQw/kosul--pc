import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_cizelge.dart';

int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
DateTime _zaman(int sn) => DateTime.fromMillisecondsSinceEpoch(sn * 1000);

/// Koçun gizli çizelgesi (`koc_cizelge`, yerel), okulda işlenenler (`okulda_islenen`,
/// senkron, deftere girer) ve takip soruları (`koc_takipler`, yerel). Koç SİLMEZ: yanlış bir
/// çizelge bloğu yerine düşük güvenli ya da düzeltilmiş yeni blok yazar.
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
  }) async {
    if (bitis != null && bitis.isBefore(baslangic)) throw ArgumentError('bitis baslangictan önce olamaz.');
    // Yeniden yazılan cevap aynı bloğu ikinci kez eklemez (eskisi aynen durur).
    final ayni = await (_db.select(_db.kocCizelge)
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

  /// Bitişi bilinmeyen bloğu kapatır ya da güveni düzeltir (yalnız bu iki alan).
  Future<bool> cizelgeDuzelt(String id, {DateTime? bitis, int? guven, String? aciklama}) async {
    final n = await (_db.update(_db.kocCizelge)..where((c) => c.id.equals(id))).write(KocCizelgeCompanion(
      bitis: bitis == null ? const Value.absent() : Value(_sn(bitis)),
      guven: guven == null ? const Value.absent() : Value(guven.clamp(1, 3)),
      aciklama: aciklama == null ? const Value.absent() : Value(aciklama),
    ));
    return n > 0;
  }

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

  Future<String> okulEkle({required DateTime tarih, required String ders, required String konu, bool? notAldi, String kaynak = 'koc', bool dyk = false}) async {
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
          createdAt: now,
          updatedAt: now,
        ));
    return id;
  }

  Future<bool> okulGuncelle(String id, {String? konu, bool? notAldi, String? notId}) async {
    final n = await (_db.update(_db.okuldaIslenen)..where((o) => o.id.equals(id))).write(OkuldaIslenenCompanion(
      konu: konu == null ? const Value.absent() : Value(konu),
      notAldi: notAldi == null ? const Value.absent() : Value(notAldi),
      notId: notId == null ? const Value.absent() : Value(notId),
      updatedAt: Value(_clock()),
    ));
    return n > 0;
  }

  /// Yalnız öğrenci siler (Koçun dosyaları).
  Future<void> okulSil(String id) => (_db.delete(_db.okuldaIslenen)..where((o) => o.id.equals(id))).go();

  Future<List<OkulKaydi>> okul({required DateTime bas}) async {
    final q = _db.select(_db.okuldaIslenen)
      ..where((o) => o.tarih.isBiggerOrEqualValue(DateTime(bas.year, bas.month, bas.day)))
      ..orderBy([(o) => OrderingTerm.asc(o.tarih), (o) => OrderingTerm.asc(o.createdAt)]);
    return [
      for (final r in await q.get()) OkulKaydi(id: r.id, tarih: r.tarih, ders: r.ders, konu: r.konu, notAldi: r.notAldi, notId: r.notId, dyk: r.yer == 'dyk'),
    ];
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
