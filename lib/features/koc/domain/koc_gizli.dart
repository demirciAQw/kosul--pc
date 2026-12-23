/// "Koçtan gizle" kuralı (saf Dart). Gizli kayıt koça giden hiçbir çıktıya
/// (özet, ilişki, arama, istek) ve okuma araçlarına girmez. Gizleme geri alınabilir
/// yalnız uygulamada; CLI/MCP gizli EKLEYEBİLİR, KALDIRAMAZ.
library;

/// `study_notes` (v10): ders notları da gizlenebilir.
const gizlenebilirTablolar = {'anlik_notes', 'question_cards', 'ink_note_pages', 'koc_sohbet', 'koc_hakkimda', 'study_notes'};

/// `koc_gizli.id`: `<tablo>:<satırId>`.
String gizliId(String tablo, String satirId) => '$tablo:$satirId';

/// `<tablo>:<satırId>` → (tablo, satırId); biçim bozuksa null.
({String tablo, String satirId})? gizliIdAyir(String id) {
  final i = id.indexOf(':');
  if (i <= 0 || i == id.length - 1) return null;
  return (tablo: id.substring(0, i), satirId: id.substring(i + 1));
}

class GizliKume {
  const GizliKume(this.ids);
  const GizliKume.bos() : ids = const {};
  final Set<String> ids;

  bool gizliMi(String tablo, String satirId) => ids.contains(gizliId(tablo, satirId));
  bool get bos => ids.isEmpty;
  int get length => ids.length;
}
