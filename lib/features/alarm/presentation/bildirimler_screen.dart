import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../koc/presentation/koc_mesaj_ayarlari_karti.dart';
import '../../settings/domain/settings.dart';
import '../../settings/settings_providers.dart';
import '../../takvim/domain/takvim.dart';
import '../alarm_providers.dart';
import '../domain/alarm.dart';
import 'alarm_parcalari.dart';
import 'bildirim_sagligi_karti.dart';

/// Bildirimler: telefonda neyin kapalı olduğu, deneme, hatırlatmalar, koçun soruları. Alarmlar kendi
/// sayfasındadır (`AlarmlarScreen`).
class BildirimlerScreen extends ConsumerStatefulWidget {
  const BildirimlerScreen({super.key});

  @override
  ConsumerState<BildirimlerScreen> createState() => _BildirimlerScreenState();
}

class _BildirimlerScreenState extends ConsumerState<BildirimlerScreen> {
  void _soyle(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));

  Future<void> _bildirimDene() async {
    final r = ref.read(reminderServiceProvider);
    if (!await r.requestPermission()) {
      ref.invalidate(bildirimSagligiProvider);
      if (mounted) _soyle('Bildirim izni kapalı. Yukarıdaki "Düzelt" ile aç.');
      return;
    }
    await r.showTest();
    ref.invalidate(bildirimSagligiProvider);
    if (mounted) _soyle('Gönderildi. Ekranın üstünden aşağı kaydırınca görünmeli.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = ref.watch(alarmAyarlariProvider).value ?? const AlarmAyarlari();
    Future<void> yaz(AlarmAyarlari y) => ref.read(alarmAyarlariProvider.notifier).guncelle(y);
    return Scaffold(
      appBar: AppBar(title: const Text('Bildirimler')),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        const BildirimSagligiKarti(),
        const SizedBox(height: 8),
        OutlinedButton.icon(key: const Key('bildirim-dene'), onPressed: _bildirimDene, icon: const Icon(Icons.notifications_active_outlined), label: const Text('Bildirim dene')),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.alarm_rounded),
            title: const Text('Alarmlar'),
            subtitle: const Text('Ders alarmı, uyanma alarmı, kendi sesin'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.alarmlar),
          ),
        ),
        const AlarmBasligi('Hatırlatmalar'),
        Card(
          child: Column(children: [
            SwitchListTile(
              title: const Text('Çalışma saatinden önce bildirim'),
              subtitle: const Text('O saatte ne yapacağını yazar. Alarmı açık olan saatte alarm çalar.'),
              value: a.hatirlat,
              onChanged: (v) => yaz(a.copyWith(hatirlat: v)),
            ),
            ListTile(title: const Text('Kaç dakika önce'), trailing: OnceSecimi(ayar: a, yaz: yaz)),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              title: const Text('Ödev ve görev hatırlatma saati'),
              subtitle: const Text('Başlangıç günü, bitişe 7, 3, 1 gün kala ve son gün'),
              trailing: Text(saatMetni(a.odevDk), style: theme.textTheme.titleMedium),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: a.odevDk ~/ 60, minute: a.odevDk % 60));
                if (t != null) await yaz(a.copyWith(odevDk: t.hour * 60 + t.minute));
              },
            ),
            if (ref.watch(settingsProvider).value case final s?) ...[
              const Divider(indent: 16, endIndent: 16),
              _gunluk('Tekrar zamanı', 'Tekrar bekleyen soruları her gün hatırlat', s.reviewReminder, s.reviewTime, (acik, t) => s.copyWith(reviewReminder: acik, reviewTime: t)),
              _gunluk('Günlük çalışma', 'Her gün çalışmaya başlamayı hatırlat', s.studyReminder, s.studyTime, (acik, t) => s.copyWith(studyReminder: acik, studyTime: t)),
            ],
          ]),
        ),
        const AlarmBasligi('Koçun raporu ve soruları'),
        const KocMesajAyarlariKarti(),
      ]),
    );
  }

  /// Her gün seçilen saatte gelen hatırlatma: anahtar + saat.
  Widget _gunluk(String baslik, String alt, bool acik, TimeOfDay saat, AppSettings Function(bool, TimeOfDay) yeni) {
    Future<void> degistir(bool a, TimeOfDay t) async {
      if (a) await ref.read(reminderServiceProvider).requestPermission();
      try {
        await ref.read(settingsProvider.notifier).change(yeni(a, t));
      } on Exception catch (_) {
        if (mounted) _soyle('Hatırlatma kurulamadı.');
      }
    }

    return SwitchListTile(
      title: Text(baslik),
      subtitle: Row(children: [
        Expanded(child: Text(alt)),
        if (acik)
          TextButton(
            onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: saat, helpText: 'Hatırlatma saati');
              if (t != null) await degistir(true, t);
            },
            child: Text(saat.format(context)),
          ),
      ]),
      value: acik,
      onChanged: (v) => degistir(v, saat),
    );
  }
}
