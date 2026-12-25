import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_istek.dart';

List<String> _ekler(String json) {
  try {
    final l = jsonDecode(json);
    return l is List ? [for (final e in l) if (e is String && e.isNotEmpty) e] : const [];
  } on FormatException {
    return const [];
  }
}

KocMesaj _mesaj(KocSohbetRow r) =>
    KocMesaj(id: r.id, rol: r.rol, metin: r.metin, zaman: r.createdAt, kaynak: r.kaynak, model: r.model, kanal: r.kanal, ekler: _ekler(r.ekler));

/// Koç sohbeti (`koc_sohbet`, senkron). Silme yalnız kullanıcı eylemiyle ([sil]).
class KocSohbetDeposu {
  KocSohbetDeposu(this._db, {DateTime Function()? clock, IdGenerator idUreteci = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = idUreteci;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static const roller = {'ogrenci', 'koc', 'ikinci_gorus'};

  Future<KocMesaj> ekle({required String rol, required String metin, String kaynak = 'ben', String? model, String? bildirimId, DateTime? zaman, String? id, bool yoksaEkle = false, String kanal = anaKanal, List<String> ekler = const []}) async {
    if (!roller.contains(rol)) throw ArgumentError.value(rol, 'rol');
    final kimlik = id ?? _ids.next();
    final t = zaman ?? _clock();
    await _db.into(_db.kocSohbet).insert(
        KocSohbetCompanion.insert(
          id: kimlik,
          rol: rol,
          metin: metin,
          kaynak: Value(kaynak),
          model: Value(model),
          bildirimId: Value(bildirimId),
          createdAt: t,
          kanal: Value(kanal),
          ekler: Value(jsonEncode(ekler)),
        ),
        mode: yoksaEkle ? InsertMode.insertOrIgnore : InsertMode.insert);
    return KocMesaj(id: kimlik, rol: rol, metin: metin, zaman: t, kaynak: kaynak, model: model, kanal: kanal, ekler: ekler);
  }

  /// En eskiden yeniye; [son] verilirse en yeni [son] mesaj. [kanal] null = tüm kanallar.
  Future<List<KocMesaj>> hepsi({int? son, String? kanal = anaKanal}) async {
    final q = _db.select(_db.kocSohbet)..orderBy([(s) => OrderingTerm.desc(s.createdAt), (s) => OrderingTerm.desc(s.id)]);
    if (kanal != null) q.where((s) => s.kanal.equals(kanal));
    if (son != null) q.limit(son);
    return [for (final r in (await q.get()).reversed) _mesaj(r)];
  }

  Stream<List<KocMesaj>> izle({String? kanal = anaKanal}) {
    final q = _db.select(_db.kocSohbet)..orderBy([(s) => OrderingTerm.asc(s.createdAt), (s) => OrderingTerm.asc(s.id)]);
    if (kanal != null) q.where((s) => s.kanal.equals(kanal));
    return q.watch().map((rows) => [for (final r in rows) _mesaj(r)]);
  }

  /// Mesaj varsa metnini değiştirir, yoksa ekler (yarıda kalan turun işlem satırı sürdürülünce
  /// tamamlanır). Dönen: yeni eklendiyse true.
  Future<bool> ekleYaDaGuncelle({required String id, required String rol, required String metin, String kaynak = 'ben', String kanal = anaKanal}) async {
    final n = await (_db.update(_db.kocSohbet)..where((s) => s.id.equals(id))).write(KocSohbetCompanion(metin: Value(metin)));
    if (n > 0) return false;
    await ekle(rol: rol, metin: metin, kaynak: kaynak, id: id, kanal: kanal);
    return true;
  }

  Future<void> sil(String id) => (_db.delete(_db.kocSohbet)..where((s) => s.id.equals(id))).go();
}
