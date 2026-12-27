import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/di/core_providers.dart';
import '../../takvim/domain/takvim.dart';
import '../../takvim/takvim_providers.dart';
import '../alarm_providers.dart';
import '../domain/alarm.dart';

/// Sıradaki alarm; yoksa null.
final siradakiAlarmProvider = Provider<AlarmCalisi?>((ref) {
  ref.watch(bugunProvider);
  final takvim = ref.watch(takvimProvider).value, planlar = ref.watch(oturumPlanlariProvider).value, alarmlar = ref.watch(alarmlarProvider).value;
  if (takvim == null || planlar == null || alarmlar == null) return null;
  return alarmCalislari(
    alarmlar: alarmlar,
    takvim: takvim,
    planlar: planlar,
    simdi: ref.watch(clockProvider)(),
    ayar: ref.watch(alarmAyarlariProvider).value ?? const AlarmAyarlari(),
  ).firstOrNull;
});

/// Bugün sayfasından Alarmlar'a geçiş: sıradaki alarmı söyler.
class AlarmlarKarti extends ConsumerWidget {
  const AlarmlarKarti({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(siradakiAlarmProvider);
    final simdi = ref.watch(clockProvider)();
    String? ne;
    if (s != null) {
      final fark = DateTime.utc(s.zaman.year, s.zaman.month, s.zaman.day).difference(DateTime.utc(simdi.year, simdi.month, simdi.day)).inDays;
      ne = 'Sıradaki: ${fark == 0 ? 'bugün' : fark == 1 ? 'yarın' : gunAdlari[s.zaman.weekday - 1]} ${saatMetni(s.zaman.hour * 60 + s.zaman.minute)}, ${s.tur.ad.toLowerCase()}';
    }
    return Card(
      child: ListTile(
        key: const Key('alarmlar-karti'),
        leading: const ToneIcon(Icons.alarm_rounded, color: KocumColors.amber),
        title: const Text('Alarmlar'),
        subtitle: Text(ne ?? 'Kurulu alarm yok. Ders ve uyanma alarmını buradan aç.'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => context.push(AppRoutes.alarmlar),
      ),
    );
  }
}
