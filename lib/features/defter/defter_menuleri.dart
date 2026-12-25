import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/di/core_providers.dart';

/// Defter menüleri: her menü bir etikettir. Varsayılan üçü (Yanlış sorular, Ders notları,
/// Günlük) sabittir; öğrencinin eklediği menüler etiket kimlikleri olarak `app_meta`
/// `defter.menuler` anahtarında sıralı tutulur. Menüyü kaldırmak etiketi ya da kayıtları silmez.
const defterMenuAnahtari = 'defter.menuler';

List<String> defterMenuleriAyristir(String? s) {
  if (s == null || s.isEmpty) return const [];
  try {
    final j = jsonDecode(s);
    return j is List ? [for (final x in j) if (x is String && x.isNotEmpty) x] : const [];
  } on FormatException {
    return const [];
  }
}

class DefterMenuDeposu {
  DefterMenuDeposu(this._db);
  final AppDatabase _db;

  Stream<List<String>> izle() => (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(defterMenuAnahtari)))
      .watchSingleOrNull()
      .map((r) => defterMenuleriAyristir(r?.metaValue));

  Future<List<String>> oku() async =>
      defterMenuleriAyristir((await (_db.select(_db.appMeta)..where((m) => m.metaKey.equals(defterMenuAnahtari))).getSingleOrNull())?.metaValue);

  Future<void> _yaz(List<String> l) =>
      _db.into(_db.appMeta).insertOnConflictUpdate(AppMetaCompanion.insert(metaKey: defterMenuAnahtari, metaValue: jsonEncode(l)));

  Future<void> ekle(String etiketId) async {
    final l = await oku();
    if (!l.contains(etiketId)) await _yaz([...l, etiketId]);
  }

  Future<void> kaldir(String etiketId) async => _yaz([for (final x in await oku()) if (x != etiketId) x]);
}

final defterMenuDeposuProvider = Provider((ref) => DefterMenuDeposu(ref.watch(appDatabaseProvider)));
final defterMenuleriProvider = StreamProvider<List<String>>((ref) => ref.watch(defterMenuDeposuProvider).izle());
