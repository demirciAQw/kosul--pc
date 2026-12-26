import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_ara.dart';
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

/// Bir sohbetin listede görünen sonu.
class KocSohbetSonu {
  const KocSohbetSonu({required this.kanal, required this.mesajId, required this.ogrenci, required this.metin, required this.ekVar, required this.adet, required this.zaman});
  final String kanal;
  final String mesajId;
  final bool ogrenci;
  final String metin;
  final bool ekVar;
  final int adet;
  final DateTime zaman;
}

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

  /// En eskiden yeniye; [son] verilirse yalnız en yeni [son] mesaj (uzun sohbet parça parça açılır).
  Stream<List<KocMesaj>> izle({String? kanal = anaKanal, int? son}) {
    final q = _db.select(_db.kocSohbet)..orderBy([(s) => OrderingTerm.desc(s.createdAt), (s) => OrderingTerm.desc(s.id)]);
    if (kanal != null) q.where((s) => s.kanal.equals(kanal));
    if (son != null) q.limit(son);
    return q.watch().map((rows) => [for (final r in rows.reversed) _mesaj(r)]);
  }

  Future<KocMesaj?> bul(String id) async {
    final r = await (_db.select(_db.kocSohbet)..where((s) => s.id.equals(id))).getSingleOrNull();
    return r == null ? null : _mesaj(r);
  }

  /// [id] mesajından (dahil) sohbetin sonuna kadar kaç mesaj var: aranan mesaja giderken bu kadarı
  /// yüklenir. Mesaj yoksa 0.
  Future<int> sondanSira(String id, String kanal) async {
    final r = await _db.customSelect(
      'SELECT COUNT(*) AS n FROM koc_sohbet s JOIN koc_sohbet h ON h.id = ? '
      'WHERE s.kanal = ? AND (s.created_at > h.created_at OR (s.created_at = h.created_at AND s.id >= h.id))',
      variables: [Variable.withString(id), Variable.withString(kanal)],
    ).getSingle();
    return r.read<int>('n');
  }

  /// Her sohbetin son mesajı ve mesaj sayısı (ana kanal dahil; "yaptıklarım" satırları sayılmaz).
  /// SQLite, `MAX` ile seçilen öbür sütunları en büyük satırdan alır.
  Selectable<KocSohbetSonu> _sonlar() => _db.customSelect(
        "SELECT kanal, id, rol, metin, ekler, COUNT(*) AS adet, MAX(created_at) AS son FROM koc_sohbet WHERE kaynak != '$kocIslemKaynagi' GROUP BY kanal",
        readsFrom: {_db.kocSohbet},
      ).map((r) => KocSohbetSonu(
            kanal: r.read<String>('kanal'),
            mesajId: r.read<String>('id'),
            ogrenci: r.read<String>('rol') == 'ogrenci',
            metin: r.read<String>('metin'),
            ekVar: _ekler(r.read<String>('ekler')).isNotEmpty,
            adet: r.read<int>('adet'),
            zaman: DateTime.fromMillisecondsSinceEpoch(r.read<int>('son') * 1000),
          ));

  Stream<Map<String, KocSohbetSonu>> sonlariIzle() => _sonlar().watch().map((l) => {for (final s in l) s.kanal: s});
  Future<Map<String, KocSohbetSonu>> sonlar() async => {for (final s in await _sonlar().get()) s.kanal: s};

  /// Ekrandaki sohbet araması: bütün kanallarda, en yeniden eskiye. Öğrencinin kendi araması olduğu
  /// için koçtan gizlenen mesajlar da çıkar.
  Future<List<KocMesaj>> ara(String sorgu, {int sinir = 40}) async {
    final kelimeler = araKelimeleri(sorgu);
    if (kelimeler.isEmpty) return const [];
    final q = _db.select(_db.kocSohbet)
      ..where((s) => s.kaynak.equals(kocIslemKaynagi).not())
      ..orderBy([(s) => OrderingTerm.desc(s.createdAt), (s) => OrderingTerm.desc(s.id)]);
    final out = <KocMesaj>[];
    for (final r in await q.get()) {
      if (!araEslesir(r.metin, kelimeler)) continue;
      out.add(_mesaj(r));
      if (out.length >= sinir) break;
    }
    return out;
  }

  /// Mesaj varsa metnini değiştirir, yoksa ekler (yarıda kalan turun işlem satırı sürdürülünce
  /// tamamlanır). Dönen: yeni eklendiyse true.
  Future<bool> ekleYaDaGuncelle({required String id, required String rol, required String metin, String kaynak = 'ben', String kanal = anaKanal}) async {
    final n = await (_db.update(_db.kocSohbet)..where((s) => s.id.equals(id))).write(KocSohbetCompanion(metin: Value(metin)));
    if (n > 0) return false;
    await ekle(rol: rol, metin: metin, kaynak: kaynak, id: id, kanal: kanal);
    return true;
  }

  Future<void> hepsiniSil(Iterable<String> idler) => (_db.delete(_db.kocSohbet)..where((s) => s.id.isIn(idler.toList()))).go();

  Future<void> sil(String id) => (_db.delete(_db.kocSohbet)..where((s) => s.id.equals(id))).go();
}
