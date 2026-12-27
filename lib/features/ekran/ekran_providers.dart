import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import '../../core/di/core_providers.dart';
import '../takvim/takvim_providers.dart';
import 'data/ekran_suresi_deposu.dart';
import 'data/ekran_suresi_kaynagi.dart';
import 'domain/ekran_suresi.dart';

/// Ölçüm kaynağı: Android'de UsageStats, başka platformda yok (iOS sonra ayrı katmanla).
final ekranSuresiKaynagiProvider = Provider<EkranSuresiKaynagi>((ref) => isAndroid ? const AndroidEkranSuresi() : const OlcumsuzEkranSuresi());

final ekranSuresiDeposuProvider = Provider((ref) => EkranSuresiDeposu(ref.watch(appDatabaseProvider)));

final ekranIzinProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(ekranSuresiKaynagiProvider).izinVarMi());

/// Günün toplamını, dünün ve bugünün etütlerini ve son oturumları ölçüp kaydeder. İzin yoksa
/// hiçbir şey yapmaz. Hata uygulamayı bozmaz (yutulur). Uygulama öne gelince çağrılır.
final ekranSuresiniOlcProvider = Provider<Future<void> Function()>((ref) => () async {
      final kaynak = ref.read(ekranSuresiKaynagiProvider);
      if (!kaynak.destekleniyor) return;
      try {
        if (!await kaynak.izinVarMi()) return;
        final depo = ref.read(ekranSuresiDeposuProvider);
        final simdi = ref.read(clockProvider)();
        // Bugün önce: süre dolarsa eksik kalan eski gün olsun.
        for (final a in gunAraliklari(simdi: simdi, olculen: await depo.gunler()).reversed) {
          final l = await kaynak.kullanim(a.bas, a.bit);
          if (l == null) return;
          // Boş geçmiş gün "kullanılmadı" değil, "kaydı kalmamış" demektir.
          if (l.isNotEmpty || a.bit == simdi) await depo.kaydet(a, l);
        }
        final araliklar = olcumAraliklari(
          takvim: await ref.read(takvimDeposuProvider).hepsi(),
          oturumlar: await depo.sonOturumlar(simdi),
          simdi: simdi,
        );
        for (final a in araliklar) {
          final l = await kaynak.kullanim(a.bas, a.bit);
          if (l == null) return; // izin bu arada kalktı
          await depo.kaydet(a, l);
        }
      } catch (_) {}
    });

/// Koç bağlamı: son bir haftanın gün toplamları, son 36 saatin etüt ve oturumları. Mesajdan hemen
/// önce ölçülür ki "şu an" eksik kalmasın. İzin kapalıysa ya da kayıt yoksa bunu söyler; ölçüm bu
/// platformda hiç yoksa boş metin.
Future<String> kocEkranOzeti(Ref ref) async {
  final kaynak = ref.read(ekranSuresiKaynagiProvider);
  if (kaynak.destekleniyor) {
    if (!await kaynak.izinVarMi()) return ekranIzinYokMetni;
    await ref.read(ekranSuresiniOlcProvider)().timeout(const Duration(seconds: 4), onTimeout: () {});
  }
  final simdi = ref.read(clockProvider)();
  final yakin = simdi.subtract(const Duration(hours: 36));
  final metin = ekranOzeti([
    for (final o in await ref.read(ekranSuresiDeposuProvider).son(baslangic: DateTime(simdi.year, simdi.month, simdi.day - 6)))
      if (o.baglam == 'gun' || !o.bas.isBefore(yakin)) o,
  ], simdi: simdi);
  return metin.isEmpty && kaynak.destekleniyor ? ekranOlcumYokMetni : metin;
}

/// Ayarlar kartı: bugünün ölçümü (izin yoksa ya da ölçüm yoksa null).
final ekranBugunProvider = FutureProvider.autoDispose<EkranOlcumu?>((ref) async {
  if (!(await ref.watch(ekranIzinProvider.future))) return null;
  await ref.read(ekranSuresiniOlcProvider)();
  final simdi = ref.read(clockProvider)();
  final l = await ref.read(ekranSuresiDeposuProvider).son(baslangic: DateTime(simdi.year, simdi.month, simdi.day));
  return l.where((o) => o.baglam == 'gun').firstOrNull;
});
