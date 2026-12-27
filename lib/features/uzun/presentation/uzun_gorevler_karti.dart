import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/di/core_providers.dart';
import '../../yapilacaklar/presentation/yapilacak_satiri.dart' show yapilacakGunAy;
import '../domain/uzun_gorev.dart';
import '../uzun_providers.dart';
import 'uzun_gorev_ekle.dart';

/// "2/5 adım · 3 Mar, 64 gün kaldı · 9 gündür ilerleme yok"
String uzunAltMetni(UzunGorev g, DateTime simdi) {
  final k = g.kalanGun(simdi);
  return [
    if (g.durum == UzunDurum.bekliyor) g.bekledigi.isEmpty ? 'Bekliyor' : 'Bekliyor: ${g.bekledigi}',
    if (g.adimlar.isNotEmpty) '${g.biten}/${g.adimlar.length} adım',
    if (k != null) '${yapilacakGunAy(g.sonTarih!)}, ${k < 0 ? '${-k} gün geçti' : k == 0 ? 'bugün son gün' : '$k gün kaldı'}',
    if (g.acik && uzunSorulur(g, simdi)) '${g.durgunGun(simdi)} gündür ilerleme yok',
  ].join(' · ');
}

/// Uzun vadeli görevler: günlük ödev ve görevlerin altında ayrı pencere. Her satırda sıradaki adım.
class UzunGorevlerKarti extends ConsumerWidget {
  const UzunGorevlerKarti({super.key, this.enCok = 4});
  final int enCok;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final acik = [for (final g in ref.watch(uzunGorevlerProvider).value ?? const <UzunGorev>[]) if (g.acik) g];
    return Card(
      key: const Key('uzun-gorevler-karti'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => context.push(AppRoutes.uzunGorevler),
            child: Row(children: [
              const ToneIcon(Icons.flag_outlined, color: KocumColors.blue),
              const SizedBox(width: 10),
              Expanded(child: Text('Uzun vadeli görevler', style: theme.textTheme.titleMedium)),
              Text(acik.isEmpty ? '' : '${acik.length}', style: theme.textTheme.labelLarge),
              IconButton(
                key: const Key('uzun-ekle'),
                tooltip: 'Uzun vadeli görev ekle',
                visualDensity: VisualDensity.compact,
                onPressed: () => uzunGorevEkle(context),
                icon: const Icon(Icons.add_rounded),
              ),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
          if (acik.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                'Haftalar süren işlerin buraya: bir kitabı bitirmek, proje, eksik konuyu kapatmak. Koç sıradaki adımı takip eder.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          else
            for (final g in acik.take(enCok)) UzunGorevSatiri(gorev: g),
          if (acik.length > enCok) TextButton(onPressed: () => context.push(AppRoutes.uzunGorevler), child: Text('Tümü (${acik.length})')),
        ]),
      ),
    );
  }
}

/// Başlık, ilerleme çubuğu ve sıradaki adım (kutusu adımı bitirir). Dokununca görevin sayfası açılır.
class UzunGorevSatiri extends ConsumerWidget {
  const UzunGorevSatiri({super.key, required this.gorev});
  final UzunGorev gorev;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final simdi = ref.watch(clockProvider)();
    final g = gorev;
    final i = g.siradaki;
    final k = g.kalanGun(simdi);
    final alt = uzunAltMetni(g, simdi);
    return InkWell(
      key: ValueKey('uzun-${g.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push(AppRoutes.uzunGorev(g.id)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 8, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(g.baslik, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (alt.isNotEmpty)
            Text(alt, style: theme.textTheme.bodySmall?.copyWith(color: g.acik && k != null && k < 0 ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant)),
          if (g.adimlar.isNotEmpty) ...[
            const SizedBox(height: 6),
            ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: g.biten / g.adimlar.length, minHeight: 5)),
          ],
          if (g.acik && i != null)
            Row(children: [
              Checkbox(
                key: ValueKey('uzun-adim-${g.id}'),
                value: false,
                activeColor: KocumColors.blue,
                visualDensity: VisualDensity.compact,
                onChanged: (_) => ref.read(uzunGorevDeposuProvider).adimIsaretle(g.id, i, true),
              ),
              Expanded(child: Text('Sıradaki: ${g.adimlar[i].metin}', style: theme.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
            ])
          else if (g.acik)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(g.adimlar.isEmpty ? 'Adımı yok: dokun, ilk adımı yaz' : 'Bütün adımlar bitti: dokun, görevi kapat',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
            ),
        ]),
      ),
    );
  }
}
