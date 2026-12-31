import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../domain/koc_mesaj_ayarlari.dart';
import '../domain/koc_mesaj_kurallari.dart' show sessizMi;
import '../koc_kontrol_servisi.dart';
import '../koc_providers.dart';

const _gunler = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

String _zamanMetni(DateTime t, DateTime simdi) {
  final bugun = DateTime(simdi.year, simdi.month, simdi.day);
  final fark = DateTime(t.year, t.month, t.day).difference(bugun).inDays;
  final ad = fark == 0 ? 'Bugün' : (fark == 1 ? 'Yarın' : _gunler[t.weekday - 1]);
  return '$ad ${dkMetni(t.hour * 60 + t.minute)}';
}

/// Koçun kendiliğinden sorduğu sorular (yerel bildirim, şablonla; Claude'a gitmez) ve uygulama kapalıyken
/// yapılan kontrol (koc_kontrol_servisi.dart).
/// Her değişiklikte `kocMesajAyarlariProvider.guncelle` mesajları yeniden planlar.
class KocMesajAyarlariKarti extends ConsumerWidget {
  const KocMesajAyarlariKarti({super.key});

  Future<void> _guncelle(WidgetRef ref, KocMesajAyarlari a) => ref.read(kocMesajAyarlariProvider.notifier).guncelle(a);

  Future<int?> _saatSec(BuildContext context, int dk) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: dk ~/ 60, minute: dk % 60));
    return t == null ? null : saatDk(t.hour, t.minute);
  }

  Future<void> _ac(BuildContext context, WidgetRef ref, KocMesajAyarlari a, bool deger) async {
    if (!deger) return _guncelle(ref, a.copyWith(acik: false));
    // Android 13+: bildirim izni. Verilmezse mesajlar açılmaz.
    var izin = true;
    if (ref.read(kocBildirimAktifProvider)) {
      izin = await ref.read(kocBildirimServisiProvider).izinIste();
    }
    if (!context.mounted) return;
    if (!izin) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bildirim izni kapalı. Android ayarlarından Koçum için bildirimi açabilirsin.')));
      return;
    }
    await _guncelle(ref, a.copyWith(acik: true));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final a = ref.watch(kocMesajAyarlariProvider).value ?? const KocMesajAyarlari();
    final simdi = ref.watch(clockProvider)();
    final onizleme = ref.watch(kocPlanOnizlemeProvider).value ?? const [];
    final susuyor = a.susuyor(simdi);

    return Card(
      key: const Key('koc-mesaj-karti'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Koç sana sorsun', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Belli bir saati yok: oturumun, çalışma saatin ya da okulun bitince, bir işi işaretleyince ya da merak ettiği bir şey olunca sorar. '
              'Sorular telefonda hazırlanır, sen cevap yazana kadar Claude\'a istek gitmez. Aynı şeyi ikinci kez sormaz.', style: theme.textTheme.bodySmall),
          SwitchListTile(
            key: const Key('koc-mesaj-ac'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Sorular açık'),
            value: a.acik,
            onChanged: (v) => _ac(context, ref, a, v),
          ),
          SwitchListTile(
            key: const Key('koc-rapor-ac'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Günün raporu'),
            subtitle: const Text('Uygulamayı o gün ilk açtığında ve okuldan geldiğinde: ödevler, çalışma saatleri, uzun vadeli görevler. Telefonda hazırlanır, token harcamaz.'),
            value: a.rapor,
            onChanged: (v) => _guncelle(ref, a.copyWith(rapor: v)),
          ),
          if (a.acik) ...[
            Text('Günde en çok kaç bildirim', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            SegmentedButton<MesajSikligi>(
              key: const Key('koc-mesaj-siklik'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: MesajSikligi.az, label: Text('Az (2)')),
                ButtonSegment(value: MesajSikligi.normal, label: Text('Normal (5)')),
                ButtonSegment(value: MesajSikligi.sik, label: Text('Sık (10)')),
              ],
              selected: {a.siklik},
              onSelectionChanged: (s) => _guncelle(ref, a.copyWith(siklik: s.first)),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('koc-kontrol-ac'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Uygulama kapalıyken kontrol et'),
              subtitle: const Text('Telefon yaklaşık yarım saatte bir ekran sürene ve ödevlerine bakar, bu token harcamaz. Söylenecek bir şey varsa mesajı koç yazar (bir küçük Claude isteği). İnternet ya da anahtar yoksa hazır metin gelir.'),
              value: a.kontrol,
              onChanged: (v) => _guncelle(ref, a.copyWith(kontrol: v)),
            ),
            if (a.kontrol) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Okuldan eve varış'),
                subtitle: const Text('Son dersten bu kadar sonra "eve geldin" sayılır'),
                trailing: DropdownButton<int>(
                  key: const Key('koc-ev-varis'),
                  value: a.evVarisDk,
                  underline: const SizedBox.shrink(),
                  items: [for (final d in evVarisSecenekleri) DropdownMenuItem(value: d, child: Text('$d dk'))],
                  onChanged: (d) => d == null ? null : _guncelle(ref, a.copyWith(evVarisDk: d)),
                ),
              ),
              if (ref.watch(kontrolKaydiProvider).value case final k?)
                Text('Son kontrol: ${_zamanMetni(k.zaman, simdi)}, ${k.ne}', key: const Key('koc-kontrol-son'), style: theme.textTheme.bodySmall),
            ],
            ListTile(
              key: const Key('koc-plan-saati'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Günlük plan saati'),
              subtitle: const Text('Her gün bakman gereken konular bildirim olarak gelir. Telefonda hazırlanır, token harcamaz.'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(a.planDk == null ? 'Kapalı' : dkMetni(a.planDk!), style: theme.textTheme.titleSmall),
                if (a.planDk != null)
                  IconButton(
                    key: const Key('koc-plan-kapat'),
                    tooltip: 'Günlük planı kapat',
                    icon: const Icon(Icons.close),
                    onPressed: () => _guncelle(ref, a.copyWith(planDk: () => null)),
                  ),
              ]),
              onTap: () async {
                final dk = await _saatSec(context, a.planDk ?? varsayilanPlanDk);
                if (dk != null) await _guncelle(ref, a.copyWith(planDk: () => dk));
              },
            ),
            const SizedBox(height: 4),
            ListTile(
              key: const Key('koc-mesaj-sessiz-basla'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Sessiz saat başlangıcı'),
              trailing: Text(dkMetni(a.sessizBasla), style: theme.textTheme.titleSmall),
              onTap: () async {
                final dk = await _saatSec(context, a.sessizBasla);
                if (dk != null) await _guncelle(ref, a.copyWith(sessizBasla: dk));
              },
            ),
            ListTile(
              key: const Key('koc-mesaj-sessiz-bit'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Sessiz saat bitişi'),
              trailing: Text(dkMetni(a.sessizBit), style: theme.textTheme.titleSmall),
              onTap: () async {
                final dk = await _saatSec(context, a.sessizBit);
                if (dk != null) await _guncelle(ref, a.copyWith(sessizBit: dk));
              },
            ),
            ListTile(
              key: const Key('koc-mesaj-yatma'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Yatma saati'),
              subtitle: Text(
                a.yatma != null && sessizMi(a.yatma!, a.sessizBasla, a.sessizBit)
                    ? 'Sessiz saat içinde; hatırlatma gelmez.'
                    : 'Boş = yatma hatırlatması yok. Tek mesaj, sessiz gelir; sonrasında o gece mesaj olmaz.',
                key: const Key('koc-mesaj-yatma-not'),
              ),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(a.yatma == null ? 'Yok' : dkMetni(a.yatma!), style: theme.textTheme.titleSmall),
                if (a.yatma != null)
                  IconButton(
                    key: const Key('koc-mesaj-yatma-temizle'),
                    tooltip: 'Yatma saatini kaldır',
                    icon: const Icon(Icons.close),
                    onPressed: () => _guncelle(ref, a.copyWith(yatma: () => null)),
                  ),
              ]),
              onTap: () async {
                final dk = await _saatSec(context, a.yatma ?? 23 * 60);
                if (dk != null) await _guncelle(ref, a.copyWith(yatma: () => dk));
              },
            ),
            const SizedBox(height: 4),
            if (susuyor)
              Row(children: [
                Expanded(child: Text('Susuyorum: ${_zamanMetni(a.susBitis!, simdi)} saatine kadar mesaj yok.', key: const Key('koc-mesaj-sus-bilgi'))),
                TextButton(
                  key: const Key('koc-mesaj-sus-kaldir'),
                  onPressed: () => _guncelle(ref, a.copyWith(susBitis: () => null)),
                  child: const Text('Susmayı kaldır'),
                ),
              ])
            else
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  key: const Key('koc-mesaj-sus'),
                  onPressed: () => _guncelle(ref, a.ucGunSus(simdi)),
                  child: const Text('3 gün sus'),
                ),
              ),
            const SizedBox(height: 12),
            Text('Sıradaki sorular', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Column(key: const Key('koc-mesaj-onizleme'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (onizleme.isEmpty) Text('Önümüzdeki üç günde planlı soru yok.', style: theme.textTheme.bodySmall),
              for (final m in onizleme)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 84, child: Text(_zamanMetni(m.zaman, simdi), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
                    Expanded(child: Text(m.metin, style: theme.textTheme.bodySmall)),
                  ]),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
