import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/koc_mesaj_kurallari.dart';

DateTime _t(int sn) => DateTime.fromMillisecondsSinceEpoch(sn * 1000);
int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Bir bildirim satırı (arayüz ve servis için).
class KocBildirimSatiri {
  const KocBildirimSatiri({required this.id, required this.no, required this.sablon, required this.metin, required this.neden, required this.zaman, required this.durum, this.acildi, this.cevaplandi});
  final String id;
  final int no;
  final String sablon;
  final String metin;
  final String neden;
  final DateTime zaman;
  final String durum;
  final DateTime? acildi;
  final DateTime? cevaplandi;

  KocBildirimKaydi get kayit => KocBildirimKaydi(zaman: zaman, sablon: sablon, durum: durum, cevaplandi: cevaplandi, acildi: acildi, metin: metin, neden: neden);
}

KocBildirimSatiri _satir(KocBildirimRow r) => KocBildirimSatiri(
      id: r.id,
      no: r.bildirimNo,
      sablon: r.sablon,
      metin: r.metin,
      neden: r.neden,
      zaman: _t(r.zaman),
      durum: r.durum,
      acildi: r.acildi == null ? null : _t(r.acildi!),
      cevaplandi: r.cevaplandi == null ? null : _t(r.cevaplandi!),
    );

/// Koç bildirim kaydı (`koc_bildirimler`, YEREL: deftere/eşitlemeye girmez). Saf Dart + Drift.
class KocBildirimDeposu {
  KocBildirimDeposu(this._db, {DateTime Function()? clock, IdGenerator idUreteci = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = idUreteci;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  /// Son [gun] günün kayıtları (iptaller dahil), eskiden yeniye.
  Future<List<KocBildirimSatiri>> sonGunler({int gun = 14}) async {
    final bas = _sn(_clock().subtract(Duration(days: gun)));
    final q = _db.select(_db.kocBildirimler)
      ..where((b) => b.zaman.isBiggerOrEqualValue(bas))
      ..orderBy([(b) => OrderingTerm.asc(b.zaman)]);
    return [for (final r in await q.get()) _satir(r)];
  }

  Future<KocBildirimSatiri?> bul(String id) async {
    final r = await (_db.select(_db.kocBildirimler)..where((b) => b.id.equals(id))).getSingleOrNull();
    return r == null ? null : _satir(r);
  }

  /// Zamanı geçmiş "planli" satırlar sistem tarafından gösterilmiş sayılır (gonderildi).
  Future<void> planlilariGecmisiGonderildi(DateTime simdi) async {
    await (_db.update(_db.kocBildirimler)..where((b) => b.durum.equals('planli') & b.zaman.isSmallerOrEqualValue(_sn(simdi))))
        .write(const KocBildirimlerCompanion(durum: Value('gonderildi')));
  }

  /// Gelecekteki "planli" satırlar yeniden planlama için iptal olur (silinmez: geçmiş kalır).
  Future<void> gelecekPlanlilariIptalEt() async {
    await (_db.update(_db.kocBildirimler)..where((b) => b.durum.equals('planli'))).write(const KocBildirimlerCompanion(durum: Value('iptal')));
  }

  Future<String> planliEkle({required int no, required PlanlananMesaj mesaj}) async {
    final id = _ids.next();
    await _db.into(_db.kocBildirimler).insert(KocBildirimlerCompanion.insert(
          id: id,
          bildirimNo: no,
          sablon: mesaj.sablon.anahtar,
          metin: mesaj.metin,
          neden: Value(mesaj.neden),
          zaman: _sn(mesaj.zaman),
          createdAt: Value(_sn(_clock())),
        ));
    return id;
  }

  /// Şimdi giden mesaj (kontrol).
  Future<String> gonderildiEkle({required int no, required MesajSablonu sablon, required String metin, required String neden, required DateTime zaman}) async {
    final id = _ids.next();
    await _db.into(_db.kocBildirimler).insert(KocBildirimlerCompanion.insert(
          id: id,
          bildirimNo: no,
          sablon: sablon.anahtar,
          metin: metin,
          neden: Value(neden),
          zaman: _sn(zaman),
          durum: const Value('gonderildi'),
          createdAt: Value(_sn(_clock())),
        ));
    return id;
  }

  /// Planlama sırasında yeniden kullanılacak sıradaki bildirim numarası için son kullanılan.
  Future<int?> sonNo() async {
    final r = await _db.customSelect("SELECT bildirim_no AS n FROM koc_bildirimler WHERE sablon != 'kontrol' ORDER BY rowid DESC LIMIT 1").getSingleOrNull();
    return r?.read<int>('n');
  }

  /// 14 günden eski iptal satırları (türev veri) silinir.
  Future<void> eskiIptalleriSil(DateTime simdi, {int gun = 14}) =>
      (_db.delete(_db.kocBildirimler)..where((b) => b.durum.equals('iptal') & b.zaman.isSmallerThanValue(_sn(simdi.subtract(Duration(days: gun)))))).go();

  /// Sağlıktan türeyen şablonlarla gelen koç mesajlarının sohbet kimlikleri (bildirim_id → şablon).
  Future<Set<String>> saglikTurevliSohbetKimlikleri(Set<String> sablonlar) async {
    if (sablonlar.isEmpty) return const {};
    final r = await _db.customSelect(
      'SELECT s.id AS id FROM koc_sohbet s JOIN koc_bildirimler b ON b.id = s.bildirim_id WHERE b.sablon IN (${List.filled(sablonlar.length, '?').join(',')})',
      variables: [for (final x in sablonlar) Variable.withString(x)],
    ).get();
    return {for (final x in r) x.read<String>('id')};
  }

  Future<void> acildiYaz(String id, DateTime t) =>
      (_db.update(_db.kocBildirimler)..where((b) => b.id.equals(id) & b.acildi.isNull())).write(KocBildirimlerCompanion(acildi: Value(_sn(t))));

  /// Öğrenci sohbete yazdı: bugün gelmiş ([simdi]'den önceki) ve henüz cevaplanmamış koç mesajları
  /// `cevaplandi` olur. Dönen: işaretlenen sayısı.
  Future<int> cevapla(DateTime simdi) async {
    final gun = DateTime(simdi.year, simdi.month, simdi.day);
    return (_db.update(_db.kocBildirimler)
          ..where((b) =>
              b.durum.equals('gonderildi') &
              b.cevaplandi.isNull() &
              b.zaman.isBiggerOrEqualValue(_sn(gun)) &
              b.zaman.isSmallerOrEqualValue(_sn(simdi))))
        .write(KocBildirimlerCompanion(cevaplandi: Value(_sn(simdi))));
  }
}

/// Öğrenci sohbete yazdı: önce zamanı geçmiş "planli" satırlar gönderilmiş sayılır, sonra bugünkü
/// cevapsızlar `cevaplandi` olur.
Future<void> kocCevapIsle(KocBildirimDeposu d, DateTime simdi) async {
  await d.planlilariGecmisiGonderildi(simdi);
  await d.cevapla(simdi);
}
