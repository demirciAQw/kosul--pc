/// Kimliklerin koça giden kısa hâli (saf Dart). Tam kimlik (36 karakter) ~20 token tutar ve bağlamda
/// onlarca kez geçer; son altı karakteri yeter. Telefon kısa kimliği geri açar.
library;

const kisaKimlikBoyu = 6;

/// Dosya yolundaki ("koc/0193….jpg") kimliğe dokunulmaz: yol tam gerekir.
final _uuid = RegExp(r'(?<![\w/.-])[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?![\w-]|\.[a-z])');

String kisaKimlik(String id) => id.replaceAllMapped(_uuid, (m) => m[0]!.substring(36 - kisaKimlikBoyu));

/// Metindeki bütün tam kimlikleri kısaltır.
String kimlikleriKisalt(String metin) => kisaKimlik(metin);
