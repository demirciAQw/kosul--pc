/// Günlük token sayacı, yaklaşık tutar, harcama sınırı ve sohbet süresi (saf Dart).
library;

import 'coach_model.dart';
import 'koc_veri.dart';

/// Bir modelin fiyatı: token başına mikro dolar (= milyon token başına dolar).
typedef KocFiyat = ({double girdi, double cikti, double okuma, double yazma, double yazmaSaat});

/// Resmî fiyatlar (platform.claude.com/docs, 29 Aralık 2026). Haiku: 100 bin token altındaki istek.
const _haiku = (girdi: 0.10, cikti: 0.50, okuma: 0.01, yazma: 0.125, yazmaSaat: 0.20);
const _sonnet = (girdi: 2.0, cikti: 10.0, okuma: 0.10, yazma: 2.5, yazmaSaat: 4.0);
const _opus = (girdi: 4.0, cikti: 20.0, okuma: 0.20, yazma: 5.0, yazmaSaat: 8.0);
const _fable = (girdi: 8.0, cikti: 40.0, okuma: 0.20, yazma: 10.0, yazmaSaat: 16.0);

/// Tanınmayan model Opus sayılır (sınır geç değil erken dolsun).
KocFiyat kocFiyati(String model) => model.contains('haiku') ? _haiku : model.contains('sonnet') ? _sonnet : model.contains('fable') ? _fable : _opus;

/// Bir web aramasının ücreti: 1000 arama 10 dolar.
const webAramaMikro = 10000;

/// Paranın gittiği işler (Ayarlar'daki döküm).
enum KocIsi {
  sohbet('sohbet', 'Koç sohbeti'),
  genel('genel', 'Genel sohbet'),
  hazir('hazir', 'Aralarda hazır tutma'),
  kontrol('kontrol', 'Koçun kendi yazdıkları'),
  web('web', 'Web\'de arama'),
  ikinci('ikinci', 'İkinci görüş'),
  ozet('ozet', 'Sohbet özetleri');

  const KocIsi(this.anahtar, this.ad);
  final String anahtar;
  final String ad;
}

/// Bir isteğin yaklaşık tutarı, mikro dolar. [birSaat]: sunucu yazılan önbelleği ayırmadıysa hepsi bir
/// saatlik sayılır.
int kocTutar(KocToken t, {required String model, bool birSaat = false, int arama = 0}) {
  final f = kocFiyati(model);
  // Haiku'da 100 bin tokeni aşan istek beş kat tutar. Tur birden çok istekse tutar fazla görünür, az değil.
  final kat = model.contains('haiku') && t.input + t.cacheRead + t.cacheCreation > 100000 ? 5 : 1;
  final saat = t.cacheSaat ?? (birSaat ? t.cacheCreation : 0);
  return (kat * (t.input * f.girdi + t.output * f.cikti + t.cacheRead * f.okuma + saat * f.yazmaSaat + (t.cacheCreation - saat) * f.yazma)).round() + arama * webAramaMikro;
}

/// "0,42 $"
String dolarMetni(int mikro) => '${(mikro / 1000000).toStringAsFixed(2).replaceAll('.', ',')} \$';

/// "12,4 sent", bir dolardan sonra "1,24 $".
String tutarMetni(int mikro) => mikro >= 1000000 ? dolarMetni(mikro) : '${(mikro / 10000).toStringAsFixed(1).replaceAll('.', ',')} sent';

class KocKullanimGunu {
  const KocKullanimGunu({required this.gun, this.istek = 0, this.input = 0, this.output = 0, this.cacheRead = 0, this.cacheCreation = 0, this.mikro = 0});
  final String gun;
  final int istek;
  final int input;
  final int output;
  final int cacheRead;
  final int cacheCreation;

  /// Günün yaklaşık tutarı (mikro dolar): sohbetler, web araması, özetler ve koçun kendi mesajları.
  final int mikro;
}

/// Günlük harcama sınırı, sent. Ayda en çok yaklaşık 15 dolar.
const varsayilanGunlukSent = 50;
const gunlukSentSecenekleri = [25, 50, 100, 200, 0];

/// Sınırın bu kadarı harcanınca haber verilir.
const sinirUyariOrani = 0.8;

/// Sınırın ne kadarı harcandı (1: doldu). [sent] <= 0 sınırsız: null.
double? sinirOrani(KocKullanimGunu? bugun, int sent) => sent <= 0 || bugun == null ? null : bugun.mikro / (sent * 10000);

bool sinirDoldu(KocKullanimGunu? bugun, int sent) => (sinirOrani(bugun, sent) ?? 0) >= 1;

const bugunlukYeterMetni = 'Bugünlük yeter. Günlük harcama sınırına geldik; yarın devam ederiz. '
    'Sınırı Ayarlar\'dan değiştirebilirsin.';

/// Sohbet süresi: ardışık mesajlar arası boşluk [bosluk]'u aşmazsa süreye eklenir.
Duration sohbetSuresi(Iterable<DateTime> zamanlar, {Duration bosluk = const Duration(minutes: 5)}) {
  final z = zamanlar.toList()..sort();
  var toplam = Duration.zero;
  for (var i = 1; i < z.length; i++) {
    final fark = z[i].difference(z[i - 1]);
    if (fark <= bosluk) toplam += fark;
  }
  return toplam;
}

/// Verilen günün sohbet süresi (yerel gün).
Duration gununSohbetSuresi(Iterable<DateTime> zamanlar, DateTime gun) =>
    sohbetSuresi([for (final t in zamanlar) if (gunAnahtari(t) == gunAnahtari(gun)) t]);
