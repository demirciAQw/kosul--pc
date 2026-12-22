import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ekran_providers.dart';

/// Ayarlar: ekran süresi izni. Telefonun kendi kullanım kaydı okunur; veri cihazda kalır,
/// yalnız etüt ve oturum özetleri koça gider.
class EkranSuresiKarti extends ConsumerStatefulWidget {
  const EkranSuresiKarti({super.key});

  @override
  ConsumerState<EkranSuresiKarti> createState() => _EkranSuresiKartiState();
}

class _EkranSuresiKartiState extends ConsumerState<EkranSuresiKarti> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Ayarlardan dönünce izin yeniden okunur.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(ekranIzinProvider);
  }

  @override
  Widget build(BuildContext context) {
    final kaynak = ref.watch(ekranSuresiKaynagiProvider);
    if (!kaynak.destekleniyor) return const SizedBox.shrink();
    final izin = ref.watch(ekranIzinProvider).value ?? false;
    return Card(
      key: const Key('ekran-suresi-karti'),
      child: ListTile(
        leading: Icon(izin ? Icons.phonelink_ring_rounded : Icons.phonelink_lock_outlined),
        title: const Text('Ekran süresi'),
        subtitle: Text(izin
            ? 'Açık. Etüt ve çalışma oturumlarında telefona ne kadar baktığın koça gider; ayrıntı cihazda kalır.'
            : 'Kapalı. Açarsan koç etütte ve oturumda telefonu ne kadar kullandığını görür. Ayarlar\'da Koçum\'a "Kullanım erişimi" ver.'),
        isThreeLine: true,
        trailing: izin
            ? null
            : FilledButton.tonal(
                onPressed: () => ref.read(ekranSuresiKaynagiProvider).izinAc(),
                child: const Text('Aç'),
              ),
      ),
    );
  }
}
