import 'package:uuid/uuid.dart';

/// Saat kaynağı; testlerde sabit zaman enjekte edebilmek için.
typedef Clock = DateTime Function();

abstract interface class IdGenerator {
  String next();
}

/// UUID v7 zamana göre sıralıdır: SQLite B-tree indekslerinde v4'e göre
/// çok daha az sayfa bölünmesi yaratır (on binlerce kayıtta fark eder).
class UuidV7Generator implements IdGenerator {
  const UuidV7Generator();
  static final _uuid = Uuid();
  static String _son = ''.padRight(13);

  /// Aynı milisaniyede üretilenler de sıralıdır: aynı saniyede yazılan mesaj ve işlem satırları
  /// kimliğe göre dizilir, yer değiştirmemeli.
  @override
  String next() {
    var id = _uuid.v7();
    while (id.substring(0, 13) == _son.substring(0, 13) && id.compareTo(_son) <= 0) {
      id = _uuid.v7();
    }
    return _son = id;
  }
}
