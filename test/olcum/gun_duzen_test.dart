// Aynı örnek gün, öbür harcama düzenleriyle ve genel sohbetle: `--dart-define=OLCUM=ucuz|guclu|genel|genel-guclu|sesli|sesli-guclu`.
// İstekler build/gun.json'a yazılır (gerçek Claude çağrısı YOK).
import 'package:kocum/features/koc/domain/koc_ayarlar.dart';
import 'package:kocum/features/koc/koc_providers.dart';

import 'gun_olcumu_test.dart' as gun;

void main() {
  const olcum = String.fromEnvironment('OLCUM', defaultValue: 'ucuz');
  final duzen = switch (olcum) { 'ucuz' => KocDuzeni.ucuz, 'guclu' || 'genel-guclu' || 'sesli-guclu' => KocDuzeni.guclu, _ => KocDuzeni.dengeli };
  gun.basta = (c) => c.read(kocAyarDeposuProvider).yaz(KocAyarlari(duzen: duzen));
  if (olcum.startsWith('genel')) {
    gun.olculen = gun.genelGun;
    gun.genelMi = true;
  }
  if (olcum.startsWith('sesli')) {
    gun.olculen = gun.sesliGun;
    gun.sesliMi = true;
  }
  gun.main();
}
