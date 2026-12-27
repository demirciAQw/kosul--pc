import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../koc/koc_providers.dart';
import '../../settings/settings_providers.dart';
import '../alarm_providers.dart';
import '../alarm_servisi.dart';

/// "Neden bildirim gelmiyor": kapalı olanlar ve açma düğmeleri.
class BildirimSagligiKarti extends ConsumerStatefulWidget {
  const BildirimSagligiKarti({super.key, this.alarmVar = false, this.yalnizSorun = false});
  final bool alarmVar;

  /// Her şey açıksa hiç görünmez.
  final bool yalnizSorun;

  @override
  ConsumerState<BildirimSagligiKarti> createState() => _BildirimSagligiKartiState();
}

class _BildirimSagligiKartiState extends ConsumerState<BildirimSagligiKarti> {
  late final AppLifecycleListener _donus = AppLifecycleListener(onResume: () => ref.invalidate(bildirimSagligiProvider));

  @override
  void initState() {
    super.initState();
    _donus;
  }

  @override
  void dispose() {
    _donus.dispose();
    super.dispose();
  }

  Future<void> _duzelt(SaglikMaddesi m) async {
    if (m.tur == 'bildirim' && await ref.read(reminderServiceProvider).requestPermission()) {
      ref.invalidate(bildirimSagligiProvider);
      await ref.read(kocYenidenPlanlaProvider)();
      // İzin verilmişti ama bir tür kapalıydı: onu ancak telefonun sayfası açar.
      if ((await ref.read(alarmServisiProvider).durum())?.kapaliKanallar.isEmpty ?? true) return;
    }
    if (!await ref.read(alarmServisiProvider).ayarAc(m.tur) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sayfa açılamadı. Telefonun Ayarlar > Uygulamalar > Koçum bölümüne bak.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = ref.watch(bildirimSagligiProvider).value;
    if (s == null) return const SizedBox.shrink();
    final l = saglikMaddeleri(s, alarmVar: widget.alarmVar);
    if (widget.yalnizSorun && l.isEmpty) return const SizedBox.shrink();
    final not = ureticiNotu(s.uretici);
    return Card(
      key: const Key('bildirim-sagligi'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ToneIcon(l.isEmpty ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded, color: l.isEmpty ? KocumColors.green : (l.any((m) => m.onemli) ? KocumColors.red : KocumColors.amber)),
            const SizedBox(width: 10),
            Expanded(child: Text(l.isEmpty ? 'Telefonun ayarları uygun' : '${l.length} ayar bildirimi engelliyor ya da geciktiriyor', style: theme.textTheme.titleMedium)),
          ]),
          for (final m in l)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(m.baslik),
              subtitle: Text(m.aciklama),
              trailing: TextButton(key: ValueKey('duzelt-${m.tur}'), onPressed: () => _duzelt(m), child: const Text('Düzelt')),
            ),
          if (s.rahatsizEtme) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Rahatsız Etme açık: bildirimler sessiz gelir, alarmlar telefonun istisnalarına göre çalar.', style: theme.textTheme.bodySmall)),
          if (not != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Yine de gelmezse: $not', style: theme.textTheme.bodySmall)),
        ]),
      ),
    );
  }
}
