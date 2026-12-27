import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../domain/alarm.dart';

Alarm _a(AlarmRow r) => Alarm(
      id: r.id,
      anahtar: r.anahtar,
      zaman: r.zaman,
      gunler: r.gunler,
      dk: r.dk,
      metin: r.metin,
      ses: r.ses == null ? null : AlarmSesi.coz(r.ses),
      durum: AlarmDurumu.coz(r.durum),
      kaynak: r.kaynak,
    );

/// Alarmlar (`alarmlar`, deftere girer) ve alarm ayarı (`app_meta`, cihaza özel).
class AlarmDeposu {
  AlarmDeposu(this._db, {DateTime Function()? clock, IdGenerator ids = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = ids;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  static const ayarAnahtari = 'alarm.ayar';
  static const hayirAnahtari = 'alarm.hayir';

  SimpleSelectStatement<$AlarmlarTable, AlarmRow> get _sorgu => _db.select(_db.alarmlar)..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)]);
  Stream<List<Alarm>> izle() => _sorgu.watch().map((l) => [for (final r in l) _a(r)]);
  Future<List<Alarm>> hepsi() async => [for (final r in await _sorgu.get()) _a(r)];

  Future<String?> _meta(String k) async => (await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(k))).getSingleOrNull())?.metaValue;
  Future<void> _metaYaz(String k, String v) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: k, metaValue: v));

  Future<AlarmAyarlari> ayarOku() async => AlarmAyarlari.ayristir(await _meta(ayarAnahtari));
  Future<void> ayarYaz(AlarmAyarlari a) => _metaYaz(ayarAnahtari, a.toJson());

  Future<Set<String>> hayirlar() async {
    try {
      final j = jsonDecode(await _meta(hayirAnahtari) ?? '[]');
      return {if (j is List) ...j.whereType<String>()};
    } on FormatException {
      return {};
    }
  }

  /// Kendi saati olan alarm: [zaman] (tek sefer) ya da [gunler] + [dk] (haftalık).
  Future<String> ekle({DateTime? zaman, int gunler = 0, int dk = 0, String metin = '', AlarmSesi? ses, AlarmDurumu durum = AlarmDurumu.acik, String kaynak = 'ben', String? anahtar}) async {
    if (anahtar == null && zaman == null && (gunler == 0 || gunler > 127 || dk < 0 || dk >= 1440)) throw ArgumentError('Alarmın günü ve saati gerekli.');
    if (zaman != null && !zaman.isAfter(_clock())) throw ArgumentError('Alarm geçmiş bir saate kurulamaz.');
    final t = _clock();
    final id = _ids.next();
    await _db.into(_db.alarmlar).insert(AlarmlarCompanion.insert(
          id: id,
          anahtar: Value(anahtar),
          zaman: Value(zaman),
          gunler: Value(gunler),
          dk: Value(dk),
          metin: Value(metin.trim()),
          ses: Value(ses?.anahtar),
          durum: Value(durum.anahtar),
          kaynak: Value(kaynak),
          createdAt: t,
          updatedAt: t,
        ));
    return id;
  }

  Future<void> guncelle(String id, {AlarmDurumu? durum, AlarmSesi? Function()? ses, String? metin}) =>
      (_db.update(_db.alarmlar)..where((t) => t.id.equals(id))).write(AlarmlarCompanion(
        durum: durum == null ? const Value.absent() : Value(durum.anahtar),
        ses: ses == null ? const Value.absent() : Value(ses()?.anahtar),
        metin: metin == null ? const Value.absent() : Value(metin.trim()),
        updatedAt: Value(_clock()),
      ));

  Future<void> sil(Iterable<String> ids) => (_db.delete(_db.alarmlar)..where((t) => t.id.isIn(ids))).go();

  /// Küçük menüdeki cevap: Evet hepsini açar, Hayır hepsini siler ve aynı saatler için yeniden
  /// sorulmaz.
  Future<void> cevapla(List<Alarm> bekleyen, bool evet) => _db.transaction(() async {
        if (evet) {
          for (final a in bekleyen) {
            await guncelle(a.id, durum: AlarmDurumu.acik);
          }
          return;
        }
        await sil([for (final a in bekleyen) a.id]);
        final h = await hayirlar()..addAll([for (final a in bekleyen) if (a.anahtar != null) a.anahtar!]);
        await _metaYaz(hayirAnahtari, jsonEncode(h.toList()..sort()));
      });

  /// Yeni çalışma saatlerinin alarmını hazırlar (açmaz). Hazırlanan sayısı döner.
  Future<int> hazirla(List<CalismaSaati> saatler) => _db.transaction(() async {
    final yeni = alarmsizSaatler(saatler, await hepsi(), await hayirlar(), _clock());
    for (final k in yeni) {
      await ekle(anahtar: k, durum: AlarmDurumu.bekliyor, kaynak: 'plan');
    }
    return yeni.length;
  });

  /// Saati geçmiş tek seferlik alarmlar ve takvimden silinmiş çalışma saatlerinin alarmları gider.
  Future<void> temizle({required Set<String> gecerli}) async {
    final simdi = _clock();
    await sil([
      for (final a in await hepsi())
        if (a.anahtar != null ? !gecerli.contains(a.anahtar) : a.zaman != null && a.zaman!.isBefore(simdi.subtract(const Duration(minutes: 10)))) a.id,
    ]);
  }
}
