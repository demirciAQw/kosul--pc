import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../alarm_providers.dart';

/// Hazırlanan alarm(lar) için çok küçük menü: Evet açar, Hayır siler. Bir plandaki bütün alarmlar
/// tek cevapla geçer. Cevap telefonda işlenir, koça mesaj gitmez.
class AlarmOnayCubugu extends ConsumerWidget {
  const AlarmOnayCubugu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(bekleyenAlarmlarProvider);
    if (l.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    Future<void> cevap(bool evet) async {
      await ref.read(alarmDeposuProvider).cevapla([for (final x in l) x.alarm], evet);
      await ref.read(alarmlariKurProvider)();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
      key: const Key('alarm-onay'),
      color: theme.colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(children: [
          Icon(Icons.alarm_rounded, size: 18, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l.length == 1 ? 'Alarm: ${l.first.metin}' : '${l.length} alarm: ${l.take(2).map((x) => x.metin).join(', ')}${l.length > 2 ? '…' : ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
            ),
          ),
          TextButton(key: const Key('alarm-evet'), onPressed: () => cevap(true), child: const Text('Evet')),
          TextButton(key: const Key('alarm-hayir'), onPressed: () => cevap(false), child: const Text('Hayır')),
        ]),
      ),
      ),
    );
  }
}
