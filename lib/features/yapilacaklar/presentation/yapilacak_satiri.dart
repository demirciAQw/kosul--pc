import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../domain/yapilacak.dart';
import '../yapilacak_providers.dart';

String _gunAy(DateTime d) {
  const aylar = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
  return '${d.day} ${aylar[d.month - 1]}';
}

/// Tek madde: onay kutusu (bitti), başlık, ders ve son tarih. Bilgisi eksik kitap
/// maddesine dokununca kitap açılır.
class YapilacakSatiri extends ConsumerWidget {
  const YapilacakSatiri({super.key, required this.yapilacak, this.sik = false});
  final Yapilacak yapilacak;
  final bool sik;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final y = yapilacak;
    final now = ref.watch(clockProvider)();
    final gecikti = y.gecikmis(now);
    final alt = [
      if (y.tur != YapilacakTuru.gorev) y.tur.ad,
      if (y.ders != null) y.ders!,
      if (y.sonTarih != null) 'son ${_gunAy(y.sonTarih!)}',
      if (y.kaynak == 'koc') 'koç ekledi',
    ].join(' · ');
    return ListTile(
      key: ValueKey('yapilacak-${y.id}'),
      dense: sik,
      contentPadding: sik ? EdgeInsets.zero : null,
      leading: Checkbox(
        value: !y.acik,
        onChanged: (v) => ref.read(yapilacakDeposuProvider).guncelle(y.id, durum: v == true ? YapilacakDurumu.bitti : YapilacakDurumu.acik),
      ),
      title: Text(
        y.baslik,
        style: TextStyle(decoration: y.acik ? null : TextDecoration.lineThrough),
        maxLines: sik ? 1 : 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: alt.isEmpty
          ? null
          : Text(alt, style: theme.textTheme.bodySmall?.copyWith(color: gecikti ? theme.colorScheme.error : null)),
      onTap: y.bagliTablo == 'books' && y.bagliId != null ? () => context.push(AppRoutes.book(y.bagliId!)) : null,
    );
  }
}
