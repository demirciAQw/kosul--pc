/// Günlük token sayacı ve sohbet süresi (saf Dart).
library;

import 'coach_model.dart';
import 'koc_veri.dart';

class KocKullanimGunu {
  const KocKullanimGunu({required this.gun, this.istek = 0, this.input = 0, this.output = 0, this.cacheRead = 0, this.cacheCreation = 0});
  final String gun;
  final int istek;
  final int input;
  final int output;
  final int cacheRead;
  final int cacheCreation;

  /// Günlük sınıra sayılan token: girdi + çıktı + önbellek yazımı. Önbellek OKUMA sayılmaz
  /// (yaklaşık onda biri fiyatına gelir).
  int get sayilan => input + output + cacheCreation;

  KocKullanimGunu ekle(KocToken t) => KocKullanimGunu(
        gun: gun,
        istek: istek + 1,
        input: input + t.input,
        output: output + t.output,
        cacheRead: cacheRead + t.cacheRead,
        cacheCreation: cacheCreation + t.cacheCreation,
      );
}

const varsayilanGunlukSinir = 300000;

/// [sinir] <= 0 sınırsız demektir.
bool sinirDoldu(KocKullanimGunu? bugun, int sinir) => sinir > 0 && bugun != null && bugun.sayilan >= sinir;

const bugunlukYeterMetni = 'Bugünlük yeter. Günlük token sınırına geldik; yarın devam ederiz. '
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
