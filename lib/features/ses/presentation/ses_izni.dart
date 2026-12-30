import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ses_motoru.dart';

/// Mikrofon açılmadan önce: telefonda ses tanıma var mı, izin verilmiş mi. İzin yoksa önce konuşmanın
/// nereye gittiği anlatılır, sonra Android'in izin penceresi açılır. true: dinlenebilir.
Future<bool> sesIzniAl(BuildContext context, WidgetRef ref) async {
  final motor = ref.read(sesMotoruProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final d = await motor.durum();
  if (!d.tanima) {
    messenger?.showSnackBar(const SnackBar(content: Text('Telefonunda ses tanıma hizmeti yok ya da kapalı. Google uygulamasını açıp yeniden dene.')));
    return false;
  }
  if (d.izin) return true;
  if (!context.mounted) return false;
  final hizmet = d.hizmet == null ? '' : ' (${d.hizmet})';
  final olur = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Mikrofon izni'),
      content: Text('Mikrofon yalnız sen açınca dinler. Konuşmanı yazıya telefonunun ses tanıma hizmeti$hizmet çevirir; sesin bunun için o hizmete gidebilir.\n\n'
          'Koçum sesini kaydetmez. Claude\'a yalnız yazısı gider.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
        FilledButton(key: const Key('ses-izin-devam'), onPressed: () => Navigator.pop(c, true), child: const Text('Devam')),
      ],
    ),
  );
  if (olur != true) return false;
  if (await motor.izinIste()) return true;
  messenger?.showSnackBar(SnackBar(
    content: const Text('Mikrofon izni kapalı. Ayarlardan açabilirsin.'),
    action: SnackBarAction(label: 'Ayarlar', onPressed: () => motor.ayarAc(ses: false)),
  ));
  return false;
}
