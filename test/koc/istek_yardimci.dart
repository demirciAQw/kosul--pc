/// Koça giden isteğin parçalarını okuyan test yardımcıları.
library;

List<Map<String, dynamic>> mesajlari(Map<String, dynamic> j) => (j['messages'] as List).cast<Map<String, dynamic>>();

/// Bir mesajın yazısı (düz metin ya da içerik blokları).
String yazisi(Map<String, dynamic> m) {
  final c = m['content'];
  return c is String ? c : [for (final b in (c as List).cast<Map<String, dynamic>>()) if (b['type'] == 'text') b['text']].join('\n');
}

/// Son öğrenci mesajı, uygulamanın eklediği saat satırı olmadan.
String sonSoru(Map<String, dynamic> j) =>
    yazisi(mesajlari(j).lastWhere((m) => m['role'] == 'user')).split('\n').where((s) => !s.startsWith('<zaman>')).join('\n');

/// Koçun gördüğü bağlam: kurallardan sonraki seyrek değişen bölüm ve konuşmanın içindeki `system` mesajı.
String baglami(Map<String, dynamic> j) {
  return [
    for (final b in (j['system'] as List).skip(1)) (b as Map)['text'] as String,
    for (final m in mesajlari(j)) if (m['role'] == 'system') yazisi(m),
  ].join('\n\n');
}
