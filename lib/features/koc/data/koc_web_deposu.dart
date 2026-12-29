import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/koc_veri.dart' show gunAnahtari;
import '../domain/koc_web.dart';

/// Günün web araması sayısı ve onay bekleyen kayıtlar (`app_meta`; eşitlenmez).
class KocWebDeposu {
  KocWebDeposu(this._db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final AppDatabase _db;
  final DateTime Function() _clock;

  static const _hak = 'koc.web', _onay = 'koc.web_onay';

  SimpleSelectStatement<$AppMetaTable, AppMetaRow> _satir(String k) => _db.select(_db.appMeta)..where((m) => m.metaKey.equals(k));
  Future<void> _yaz(String k, Object? v) => _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: k, metaValue: jsonEncode(v)));

  int _coz(String? json) {
    try {
      final j = json == null ? null : jsonDecode(json);
      return j is Map && j['gun'] == gunAnahtari(_clock()) && j['adet'] is int ? j['adet'] as int : 0;
    } on FormatException {
      return 0;
    }
  }

  Future<int> bugun() async => _coz((await _satir(_hak).getSingleOrNull())?.metaValue);
  Stream<int> bugunIzle() => _satir(_hak).watchSingleOrNull().map((r) => _coz(r?.metaValue));

  Future<void> _sayac(int adet) => _yaz(_hak, {'gun': gunAnahtari(_clock()), 'adet': math.max<int>(0, adet)});

  /// Arama gitmeden hakkı düşer: istek yarıda kopsa da günlük sınır aşılmaz. Dönen: ayrılan (0: hak bitti).
  Future<int> ayir(int istenen, {int sinir = webGunlukSinir}) => _db.transaction(() async {
        final n = await bugun();
        final verilen = math.min<int>(istenen, sinir - n);
        if (verilen <= 0) return 0;
        await _sayac(n + verilen);
        return verilen;
      });

  /// Arama bitti: kullanılmayan hak geri verilir.
  Future<void> kesinlestir({required int ayrilan, required int kullanilan}) => _db.transaction(() async => _sayac(await bugun() - ayrilan + kullanilan));

  Future<List<WebOnayi>> onaylar() async => WebOnayi.coz((await _satir(_onay).getSingleOrNull())?.metaValue);
  Stream<List<WebOnayi>> onayIzle() => _satir(_onay).watchSingleOrNull().map((r) => WebOnayi.coz(r?.metaValue));

  /// Aynı cevabın onayı ikinci kez eklenmez.
  Future<void> onayEkle(WebOnayi o) => _db.transaction(() async => _yaz(_onay, [for (final x in await onaylar()) if (x.id != o.id) x.toJson(), o.toJson()]));

  /// Listeden çıkarır; başka bir dokunuş daha önce çıkardıysa null.
  Future<WebOnayi?> onayAl(String id) => _db.transaction(() async {
        final l = await onaylar();
        final o = l.where((x) => x.id == id).firstOrNull;
        if (o != null) await _yaz(_onay, [for (final x in l) if (x.id != id) x.toJson()]);
        return o;
      });
}
