import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';

/// Koça/araçlara hangi veri türünün kaç satırının verildiğini kaydeder (YEREL tablo).
/// İçerik YAZILMAZ: yalnız tür adları ve sayılar.
abstract class OkumaGunlugu {
  Future<void> yaz({required String kanal, required String komut, required List<String> turler, required Map<String, int> adet});
}

const okumaKanallari = {'uygulama', 'cli', 'mcp'};
const okumaKomutlari = {'ozet', 'iliski', 'ara', 'sohbet', 'ikinci_gorus'};

const _insert = 'INSERT INTO koc_okuma_gunlugu (id, zaman, kanal, komut, turler, adet) VALUES (?, ?, ?, ?, ?, ?)';

class DbOkumaGunlugu implements OkumaGunlugu {
  DbOkumaGunlugu(this._db, {DateTime Function()? clock, IdGenerator idUreteci = const UuidV7Generator()})
      : _clock = clock ?? DateTime.now,
        _ids = idUreteci;
  final AppDatabase _db;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  @override
  Future<void> yaz({required String kanal, required String komut, required List<String> turler, required Map<String, int> adet}) async {
    await _ekle(kanal, komut, turler, adet);
  }

  Future<void> _ekle(String kanal, String komut, List<String> turler, Map<String, int> adet) => _db.customInsert(
        _insert,
        variables: [
          Variable.withString(_ids.next()),
          Variable.withInt(_clock().millisecondsSinceEpoch ~/ 1000),
          Variable.withString(kanal),
          Variable.withString(komut),
          Variable.withString(jsonEncode(turler)),
          Variable.withString(jsonEncode(adet)),
        ],
      );
}

/// MCP gibi `PRAGMA query_only = ON` açıkken yazması gereken kanal: tek satırlık
/// günlük için kilidi AÇAR, sabit INSERT'ü yazar, `finally` ile HER DURUMDA yeniden kilitler.
class KilitliDbOkumaGunlugu extends DbOkumaGunlugu {
  KilitliDbOkumaGunlugu(this._kilitliDb, {super.clock, super.idUreteci}) : super(_kilitliDb);
  final AppDatabase _kilitliDb;

  @override
  Future<void> yaz({required String kanal, required String komut, required List<String> turler, required Map<String, int> adet}) async {
    // Kilit açıksa yazdıktan sonra YENİDEN kilitlenir; zaten açıksa (kilitsiz) dokunulmaz.
    final kilitliydi = (await _kilitliDb.customSelect('PRAGMA query_only').getSingle()).read<int>('query_only') == 1;
    if (!kilitliydi) return _ekle(kanal, komut, turler, adet);
    await _kilitliDb.customStatement('PRAGMA query_only = OFF');
    try {
      await _ekle(kanal, komut, turler, adet);
    } finally {
      await _kilitliDb.customStatement('PRAGMA query_only = ON');
    }
  }
}

/// Testte ve günlük istenmeyen yerde.
class BosOkumaGunlugu implements OkumaGunlugu {
  const BosOkumaGunlugu();
  @override
  Future<void> yaz({required String kanal, required String komut, required List<String> turler, required Map<String, int> adet}) async {}
}
