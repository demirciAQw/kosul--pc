// Örnek gün, "Aralarda hazır tut" açıkken: oturumlar arasında telefon uygulamayı kurulan anda uyandırır ve önbellek
// tazelenir. İstekler build/gun.json'a yazılır (gerçek Claude çağrısı YOK).
import 'dart:io';

import 'package:kocum/features/koc/koc_kontrol_koprusu.dart';
import 'package:kocum/features/koc/koc_kontrol_servisi.dart';
import 'package:kocum/features/koc/koc_providers.dart';
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/domain/koc_mesaj_ayarlari.dart';

import 'gun_olcumu_test.dart' as gun;

class _Kopru extends KontrolKoprusu {
  _Kopru(this.yaz);
  final void Function(DateTime?) yaz;
  @override
  Future<void> kur(DateTime? t) async => yaz(t);
}

void main() {
  DateTime? sonraki;
  final dosya = File('${Directory.systemTemp.createTempSync('sicak').path}/koc_sicak.json');
  gun.ekAyar = () => [
        kocBildirimAktifProvider.overrideWithValue(true),
        kocMesajVarsayilanAcikProvider.overrideWithValue(true),
        kocSicakDosyaProvider.overrideWithValue(dosya),
        kontrolKoprusuProvider.overrideWithValue(_Kopru((t) => sonraki = t)),
      ];
  gun.basta = (c) => c.read(kocAyarDeposuProvider).yaz(const KocAyarlari(hazir: true, duzen: KocDuzeni.guclu));
  gun.arada = (kap, son, bit, saat) async {
    // Kontrol mesajları bu ölçümün dışında: yalnız hazır tutma.
    final ilk = kap();
    await ilk.read(kocAyarDeposuProvider).mesajYaz(const KocMesajAyarlari(acik: true, kontrol: false));
    await ilk.read(kontroluKurProvider)();
    ilk.dispose();
    while (sonraki != null && sonraki!.isBefore(bit)) {
      saat(sonraki!.add(const Duration(seconds: 20)));
      final c = kap();
      final (:ne, :planla) = await c.read(kocVakitProvider)();
      // ignore: avoid_print
      print('TELEFON ${sonraki!.toIso8601String()} $ne');
      await c.read(kontroluKurProvider)();
      c.dispose();
    }
  };
  gun.main();
}
