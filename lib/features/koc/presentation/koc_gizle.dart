import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../koc_providers.dart';

/// Kaydı koçtan gizler / gizliliğini kaldırır (uygulamada kullanıcı eylemi).
Future<void> kocGizleDegistir(WidgetRef ref, String tablo, String satirId) async {
  final depo = ref.read(kocGizliDeposuProvider);
  if (await depo.gizliMi(tablo, satirId)) {
    await depo.kaldir(tablo, satirId);
  } else {
    await depo.ekle(tablo, satirId);
  }
}

const kocGizleBilgisi = 'Daha önce koça gönderilmiş içerik gizlenince geri alınmaz.';

/// AppBar düğmesi: gizliyse kilit simgesi ("Gizliliği kaldır"), değilse "Koçtan gizle".
class KocGizleButton extends ConsumerWidget {
  const KocGizleButton({super.key, required this.tablo, required this.satirId});
  final String tablo;
  final String satirId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gizli = ref.watch(kocGizliProvider).value?.gizliMi(tablo, satirId) ?? false;
    return IconButton(
      key: Key('koc-gizle-$tablo-$satirId'),
      tooltip: gizli ? 'Gizliliği kaldır (koç görebilir)' : 'Koçtan gizle',
      icon: Icon(gizli ? Icons.lock : Icons.lock_open_outlined),
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        final yeniGizli = !gizli;
        await kocGizleDegistir(ref, tablo, satirId);
        messenger.showSnackBar(SnackBar(content: Text(yeniGizli ? 'Koçtan gizlendi. $kocGizleBilgisi' : 'Gizlilik kaldırıldı.')));
      },
    );
  }
}

/// Bir kaydın gizli olup olmadığı (menü açılırken okunur; `read`, build dışı çağrılabilsin).
bool kocGizliMi(WidgetRef ref, String tablo, String satirId) => ref.read(kocGizliProvider).value?.gizliMi(tablo, satirId) ?? false;
