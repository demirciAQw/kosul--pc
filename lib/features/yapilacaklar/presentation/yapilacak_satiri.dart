import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../koc/domain/koc_sorular.dart';
import '../../koc/koc_providers.dart';
import '../../koc/presentation/koc_soruyor.dart';
import '../../takvim/domain/calisma_saatleri.dart' show gunAnahtariYaz;
import '../domain/yapilacak.dart';
import '../yapilacak_providers.dart';
import 'yapilacak_duzenle.dart';

String yapilacakGunAy(DateTime d) {
  const aylar = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
  return '${d.day} ${aylar[d.month - 1]}';
}

/// "bugün son gün", "3 gün kaldı", "2 gün gecikti"; başlamadıysa ne zaman başlayacağı.
String? yapilacakSuresi(Yapilacak y, DateTime simdi) {
  if (!y.acik) return null;
  if (!y.basladi(simdi)) return '${yapilacakGunAy(y.baslangic!)} başlıyor';
  final k = y.kalanGun(simdi);
  if (k == null) return null;
  return k < 0 ? '${-k} gün gecikti' : (k == 0 ? 'bugün son gün' : (k == 1 ? 'yarın son gün' : '$k gün kaldı'));
}

/// Tek madde: kutu (mavi tik), başlık, ders ve kalan gün. Kutuyu işaretleyince koç o iş hakkında
/// sorar. Dokununca düzenlenir; bilgisi eksik kitap maddesinde kitap açılır.
class YapilacakSatiri extends ConsumerWidget {
  const YapilacakSatiri({super.key, required this.yapilacak, this.sik = false});
  final Yapilacak yapilacak;
  final bool sik;

  Future<void> _isaretle(BuildContext context, WidgetRef ref, bool dolu) async {
    final y = yapilacak;
    final simdi = ref.read(clockProvider)();
    // Satır, işaretlenince listeden çıkabilir: pencere üst gezginden, veri kapsayıcıdan alınır.
    final kok = Navigator.of(context, rootNavigator: true).context;
    final kapsam = ProviderScope.containerOf(context, listen: false);
    await kapsam.read(yapilacakDeposuProvider).isaretle(y, dolu);
    if (!dolu || y.tur == YapilacakTuru.eksikBilgi || !kok.mounted) return;
    final ayar = await kapsam.read(kocMesajAyarlariProvider.future);
    if (!ayar.acik || !kok.mounted) return;
    await kocSoruyuAc(kok, yapilacakSorusu(id: y.id, baslik: y.baslik, odev: y.tur == YapilacakTuru.odev, gun: y.herGun ? gunAnahtariYaz(simdi) : null));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final y = yapilacak;
    final now = ref.watch(clockProvider)();
    final gecikti = y.gecikmis(now);
    final dolu = y.isaretli(now);
    final sure = yapilacakSuresi(y, now);
    final alt = [
      if (y.tur != YapilacakTuru.gorev) y.tur.ad,
      if (y.ders != null) y.ders!,
      if (y.herGun) 'her gün, ${y.bitenGunler.length} gün yapıldı',
      if (y.sonTarih != null) 'son ${yapilacakGunAy(y.sonTarih!)}',
      if (sure != null) sure,
      if (y.kaynak == 'koc') 'koç ekledi',
    ].join(' · ');
    return ListTile(
      key: ValueKey('yapilacak-${y.id}'),
      dense: sik,
      contentPadding: sik ? EdgeInsets.zero : null,
      leading: Checkbox(
        value: dolu,
        activeColor: KocumColors.blue,
        checkColor: Colors.white,
        onChanged: (v) => _isaretle(context, ref, v == true),
      ),
      title: Text(
        y.baslik,
        style: TextStyle(decoration: dolu ? TextDecoration.lineThrough : null, color: dolu ? theme.colorScheme.onSurfaceVariant : null),
        maxLines: sik ? 1 : 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: alt.isEmpty ? null : Text(alt, style: theme.textTheme.bodySmall?.copyWith(color: gecikti ? theme.colorScheme.error : null)),
      onTap: y.bagliTablo == 'books' && y.bagliId != null ? () => context.push(AppRoutes.book(y.bagliId!)) : () => yapilacakDuzenle(context, ref, yapilacak: y),
    );
  }
}
