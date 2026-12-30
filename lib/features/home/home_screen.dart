import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/utils/formatters.dart';
import '../../core/di/core_providers.dart';
import '../alarm/alarm_providers.dart';
import '../alarm/presentation/alarm_onay.dart';
import '../alarm/presentation/alarmlar_karti.dart';
import '../anlik/presentation/sleep_card.dart';
import '../koc/domain/koc_istek.dart';
import '../koc/koc_providers.dart';
import '../koc/presentation/gun_raporu_karti.dart';
import '../koc/presentation/koc_soruyor.dart';
import '../takvim/domain/calisma_saatleri.dart';
import '../takvim/domain/takvim.dart';
import '../takvim/presentation/calisma_duzenle.dart';
import '../takvim/presentation/saat_eksik_karti.dart';
import '../takvim/takvim_providers.dart';
import '../uzun/presentation/uzun_gorevler_karti.dart';
import '../yapilacaklar/yapilacak_providers.dart';
import '../yapilacaklar/presentation/yapilacak_duzenle.dart';
import '../yapilacaklar/presentation/yapilacak_satiri.dart';
import '../library/presentation/library_sheet.dart';
import '../planning/domain/planning.dart';
import '../planning/planning_providers.dart';
import '../question_bank/question_bank_providers.dart';
import '../study_session/domain/study_session.dart';
import '../study_session/presentation/widgets/elapsed_clock.dart';
import '../study_session/study_session_providers.dart';
import '../../app/palette.dart';
import '../../app/widgets/tone_icon.dart';

/// Bugün: günün raporu ve oturum kartı üstte, sonra takvim, yapılacaklar, uzun vadeli görevler ve
/// alarmlar; en altta "Koça yaz".
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _kocaYaz = TextEditingController();

  @override
  void dispose() {
    _kocaYaz.dispose();
    super.dispose();
  }

  /// Ana kanala yazar ve Koç sekmesine geçer; yanıt orada akar.
  void _kocaGonder() {
    final t = _kocaYaz.text.trim();
    if (t.isEmpty) return;
    _kocaYaz.clear();
    FocusScope.of(context).unfocus();
    ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t, kanal: anaKanal);
    context.go(AppRoutes.koc);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final running = ref.watch(runningSessionProvider).value;
    final pending = ref.watch(pendingSessionsProvider).value ?? const <StudySession>[];
    final due = ref.watch(dueCountProvider).value ?? 0;
    final incomplete = ref.watch(incompleteCountProvider);
    ref.watch(bugunProvider);
    final now = ref.watch(clockProvider)();
    final plans = ref.watch(plansProvider).value ?? const <StudyPlan>[];
    final activePlans = [for (final p in plans) if (!p.isCompleted && !p.isExpired(now)) p];
    final gonderiyor = ref.watch(kocSohbetDenetleyiciProvider.select((d) => d.gonderiyor));

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/icon/logo.png', width: 30, height: 30),
            ),
            const SizedBox(width: 10),
            const Text('Bugün'),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('bugun-alarmlar'),
            tooltip: 'Alarmlar',
            onPressed: () => context.push(AppRoutes.alarmlar),
            icon: const Icon(Icons.alarm_rounded),
          ),
          IconButton(
            tooltip: 'Eksiklerini doldur',
            onPressed: pending.isEmpty ? null : () => _openPending(context, pending),
            icon: Badge.count(
              count: pending.length,
              isLabelVisible: pending.isNotEmpty,
              child: const Icon(Icons.fact_check_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Geçmiş oturumlar',
            onPressed: () => context.push(AppRoutes.sessions),
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'Ayarlar ve araçlar',
            onPressed: () => context.push(AppRoutes.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                const _BildirimKapaliKarti(),
                const GunRaporuKarti(),
                const KocSoruyorKarti(),
                const SaatEksikKarti(),
                const AlarmOnayCubugu(),
                if (running != null) _RunningCard(session: running) else const _StartCard(),
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Card(
                    color: theme.colorScheme.tertiaryContainer,
                    child: ListTile(
                      leading: ToneIcon(Icons.pending_actions_outlined, color: KocumColors.amber),
                      title: const Text('Eksiklerini doldur'),
                      subtitle: Text('${pending.length} oturumun doğru/yanlış sayıları bekliyor'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _openPending(context, pending),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _BugunTakvimKarti(simdi: now),
                const SizedBox(height: 8),
                const _YapilacaklarKarti(),
                const SizedBox(height: 8),
                const UzunGorevlerKarti(),
                const SizedBox(height: 8),
                const AlarmlarKarti(),
                if (incomplete > 0) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: ToneIcon(Icons.pending_actions_outlined, color: KocumColors.amber),
                      title: const Text('Eksik sorular'),
                      subtitle: Text('$incomplete sorunun fotoğrafı, çözümü ya da nedeni eksik'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push(AppRoutes.incompleteQuestions),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: _KucukKart(
                      ikon: Icons.replay_rounded,
                      renk: KocumColors.red,
                      baslik: 'Yanlışlarım',
                      alt: due > 0 ? '$due soru tekrar bekliyor' : 'Bugün tekrar yok',
                      onTap: () => context.push(AppRoutes.review),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _KucukKart(
                      ikon: Icons.event_note_outlined,
                      renk: KocumColors.green,
                      baslik: 'Planlarım',
                      alt: activePlans.isEmpty ? 'Süren plan yok' : '${activePlans.length} plan sürüyor',
                      onTap: () => context.push(AppRoutes.plan),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                const SleepCard(),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: const Text('Soru ekle'),
                      onPressed: () => context.push(AppRoutes.newQuestion),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('Not ekle'),
                      onPressed: () => context.push(AppRoutes.newNote),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.assignment_outlined, size: 18),
                      label: const Text('Deneme ekle'),
                      onPressed: () => context.push(AppRoutes.newMockExam),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.auto_stories_outlined, size: 18),
                      label: const Text('Kitap ekle'),
                      onPressed: () => showLibrarySheet(context),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.file_open_outlined, size: 18),
                      label: const Text('JSON şablonu'),
                      onPressed: () => importBookTemplateFlow(context, ref),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Material(
            color: theme.colorScheme.surfaceContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('bugun-koca-yaz'),
                    controller: _kocaYaz,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _kocaGonder(),
                    decoration: const InputDecoration(
                      hintText: 'Koça yaz: "345 türev çalışacağım"',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Koça gönder',
                  onPressed: gonderiyor ? null : _kocaGonder,
                  icon: const Icon(Icons.send_rounded),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  void _openPending(BuildContext context, List<StudySession> pending) {
    if (pending.length == 1) {
      context.push(AppRoutes.sessionResults(pending.first.id));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Sonuç bekleyen oturumlar')),
            for (final s in pending)
              ListTile(
                title: Text(formatShortDate(s.startedAt)),
                subtitle: Text('${formatDuration(s.elapsedAt(DateTime.now()))} süre, ${s.items.length} bölüm'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.pop(sheet);
                  context.push(AppRoutes.sessionResults(s.id));
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Oturum başlat', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Kitaplardan ve kitapsız ne çalışacağını seç; ya da aşağıdan koça yaz, o hazırlasın.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.push(AppRoutes.newSession),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Ne çalışacaksın?'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RunningCard extends StatelessWidget {
  const _RunningCard({required this.session});
  final StudySession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push(AppRoutes.activeSession),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Oturum sürüyor',
                        style: theme.textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
                    ElapsedClock(
                      startedAt: session.startedAt,
                      style: theme.textTheme.displaySmall?.copyWith(color: scheme.onPrimaryContainer),
                    ),
                    Text('${session.items.length} bölüm',
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onPrimaryContainer)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onPrimaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}

class _KucukKart extends StatelessWidget {
  const _KucukKart({required this.ikon, required this.renk, required this.baslik, required this.alt, required this.onTap});
  final IconData ikon;
  final Color renk;
  final String baslik;
  final String alt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            ToneIcon(ikon, color: renk),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(baslik, style: theme.textTheme.titleSmall),
                Text(alt, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Bugünün takvimi: saat sırasıyla kalemler, şu anki kalem vurgulu, boş aralıklar.
class _BugunTakvimKarti extends ConsumerWidget {
  const _BugunTakvimKarti({required this.simdi});
  final DateTime simdi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hepsi = ref.watch(takvimProvider).value ?? const <TakvimKalemi>[];
    final planlar = ref.watch(oturumPlanlariProvider).value ?? const <OturumPlani>[];
    final calismalar = calismaSaatleri(hepsi, planlar, simdi);
    // Takvimin kalemleri ve bugünün tek seferlik çalışmaları, saat sırasıyla.
    final bugun = <(int, TakvimKalemi?, CalismaSaati?)>[
      for (final k in gununKalemleri(hepsi, simdi)) (k.baslangicDk, k, calismalar.where((c) => c.takvimId == k.id).firstOrNull),
      for (final c in calismalar)
        if (c.takvimId == null) (c.bas.hour * 60 + c.bas.minute, null, c),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final dk = simdi.hour * 60 + simdi.minute;
    final bos = bosAraliklar(hepsi, simdi);
    final siradakiBos = bos.where((b) => b.$2 > dk).firstOrNull;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(AppRoutes.takvim),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ToneIcon(Icons.calendar_month_rounded, color: KocumColors.blue),
              const SizedBox(width: 10),
              Expanded(child: Text('${gunAdlari[simdi.weekday - 1]} programı', style: theme.textTheme.titleMedium)),
              IconButton(
                key: const Key('calisma-ekle'),
                tooltip: 'Bugüne çalışma ekle',
                visualDensity: VisualDensity.compact,
                onPressed: () => calismaDuzenle(context),
                icon: const Icon(Icons.add_rounded),
              ),
              const Icon(Icons.chevron_right_rounded),
            ]),
            const SizedBox(height: 8),
            if (hepsi.isEmpty && bugun.isEmpty)
              Text(
                'Takvimin boş. Ders, etüt, yemek ve uyku saatlerini ekle, ders programının fotoğrafını çek ya da koça söyle. '
                'Koç bu saatlerde seni rahatsız etmez.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else if (bugun.isEmpty)
              Text('Bugün için kalem yok.', style: theme.textTheme.bodyMedium)
            else
              for (final (_, k, c) in bugun)
                if (c != null)
                  CalismaSatiri(calisma: c, simdi: simdi)
                else
                  _TakvimSatiri(kalem: k!, simdi: k.kapsar(simdi), gecti: !k.geceyiGecer && k.bitisDk <= dk),
            if (siradakiBos != null) ...[
              const SizedBox(height: 6),
              Text(
                'Sıradaki boş zamanın: ${saatMetni(siradakiBos.$1 < dk ? dk : siradakiBos.$1)}–${saatMetni(siradakiBos.$2)}',
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Bildirimler telefonda kapalıysa tek satır uyarı; kapalı değilse hiçbir şey.
class _BildirimKapaliKarti extends ConsumerWidget {
  const _BildirimKapaliKarti();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(bildirimSagligiProvider).value;
    if (s == null || s.bildirim) return const SizedBox.shrink();
    return Card(
      key: const Key('bildirim-kapali'),
      child: ListTile(
        leading: const ToneIcon(Icons.notifications_off_outlined, color: KocumColors.red),
        title: const Text('Bildirimler kapalı'),
        subtitle: const Text('Koçun soruları, hatırlatmalar ve alarmlar gelmez. Açmak için dokun.'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.push(AppRoutes.bildirimler),
      ),
    );
  }
}

class _TakvimSatiri extends StatelessWidget {
  const _TakvimSatiri({required this.kalem, required this.simdi, required this.gecti});
  final TakvimKalemi kalem;
  final bool simdi;
  final bool gecti;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final renk = takvimTuruRengi(kalem.tur);
    final stil = theme.textTheme.bodyMedium?.copyWith(
      color: gecti ? theme.colorScheme.onSurfaceVariant : null,
      fontWeight: simdi ? FontWeight.w700 : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 92, child: Text(kalem.saatAraligi, style: theme.textTheme.labelMedium)),
        Container(width: 4, height: 22, decoration: BoxDecoration(color: renk, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Expanded(child: Text('${kalem.baslik}${kalem.yer == null ? '' : ' · ${kalem.yer}'}', style: stil, maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (simdi)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(8)),
            child: Text('şimdi', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onPrimary)),
          ),
      ]),
    );
  }
}

/// Türün rengi (takvim ekranı da kullanır).
Color takvimTuruRengi(TakvimTuru t) => switch (t) {
      TakvimTuru.ders => KocumColors.blue,
      TakvimTuru.etut => KocumColors.green,
      TakvimTuru.uyku => KocumColors.grey700,
      TakvimTuru.yemek => KocumColors.amber,
      TakvimTuru.yurt => KocumColors.red,
      TakvimTuru.carsi => KocumColors.amber,
      TakvimTuru.yer => KocumColors.grey700,
      TakvimTuru.diger => KocumColors.grey700,
    };

/// Bugünün işleri: başlamış açıklar ve bugün bitirilenler (mavi tikli kalır), en çok altı madde.
class _YapilacaklarKarti extends ConsumerWidget {
  const _YapilacaklarKarti();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    ref.watch(bugunProvider);
    final simdi = ref.watch(clockProvider)();
    final hepsi = ref.watch(bugununIsleriProvider);
    final acik = [for (final y in hepsi) if (!y.isaretli(simdi)) y];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => context.push(AppRoutes.yapilacaklar),
            child: Row(children: [
              ToneIcon(Icons.checklist_rounded, color: KocumColors.green),
              const SizedBox(width: 10),
              Expanded(child: Text('Ödevler ve görevler', style: theme.textTheme.titleMedium)),
              Text(acik.isEmpty ? '' : '${acik.length}', style: theme.textTheme.labelLarge),
              IconButton(
                key: const Key('yapilacak-ekle'),
                tooltip: 'Ödev ya da görev ekle',
                visualDensity: VisualDensity.compact,
                onPressed: () => yapilacakDuzenle(context, ref),
                icon: const Icon(Icons.add_rounded),
              ),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
          if (hepsi.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text('Açık iş yok. Ödevini koça yazarsan o ekler.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            )
          else
            for (final y in hepsi.take(6)) YapilacakSatiri(yapilacak: y, sik: true),
          if (hepsi.length > 6)
            TextButton(onPressed: () => context.push(AppRoutes.yapilacaklar), child: Text('Tümü (${acik.length} açık)')),
        ]),
      ),
    );
  }
}
