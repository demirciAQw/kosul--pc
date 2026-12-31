/// Cevaplanmamış koç sorusu varken koç başka mesaj yanıtlamaz (saf Dart). Claude'a istek gitmez.
/// Zor durumdaki öğrenci ve sorunun cevabını yazan mesaj HER ZAMAN geçer.
library;

import 'koc_sorular.dart';
import 'koc_yol.dart';

/// [mesaj] bekleyen [soru]ya rağmen koça gider mi. [oncekiler]: öğrencinin son saatlerdeki mesajları.
bool kilidiGecer(KocSoru soru, String mesaj, {List<String> ekler = const [], Iterable<String> oncekiler = const []}) {
  if (!soru.olay.kilitler) return true;
  if (zorDurumda(mesaj, oncekiler)) return true;
  if (soru.olay == SoruOlayi.yanlis) return ekler.isNotEmpty;
  return const {SoruOlayi.okul, SoruOlayi.kurs, SoruOlayi.calisma}.contains(soru.olay) && yaptiginiAnlatiyor(mesaj);
}

String kilitMetni(KocSoru soru) => 'Önce benim sorum: ${soru.metin}\n'
    'Yukarıdaki sorudan cevapla, sonra mesajında "Yeniden yaz"a bas.';
