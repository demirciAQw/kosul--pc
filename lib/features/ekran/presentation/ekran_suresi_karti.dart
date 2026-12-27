import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/ekran_suresi.dart';
import '../ekran_providers.dart';

/// Ayarlar: ekran süresi izni. Telefonun kendi kullanım kaydı okunur; gün, etüt ve oturum
/// özetleri koça (Claude'a) gider, uygulama içinde ne yapıldığı okunmaz.
class EkranSuresiKarti extends ConsumerStatefulWidget {
  const EkranSuresiKarti({super.key});

  @override
  ConsumerState<EkranSuresiKarti> createState() => _EkranSuresiKartiState();
}

class _EkranSuresiKartiState extends ConsumerState<EkranSuresiKarti> with WidgetsBindingObserver {
  /// "Aç"a basılıp Ayarlar'a gidildi; dönüşte izin hâlâ kapalıysa yardım gösterilir.
  bool _ayaraGitti = false;

  /// "Açılmıyor mu?" ile yardım kendiliğinden de açılır.
  bool _yardimAcik = false;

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
    final yardim = !izin && (_ayaraGitti || _yardimAcik);
    final bugun = izin ? ref.watch(ekranBugunProvider).value : null;
    return Card(
      key: const Key('ekran-suresi-karti'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: Icon(izin ? Icons.phonelink_ring_rounded : Icons.phonelink_lock_outlined),
          title: const Text('Ekran süresi'),
          subtitle: Text(izin
              ? 'Açık. Hangi uygulamada ne kadar kaldığın gün gün koça gider (Claude\'a gönderilir). Uygulamaların içinde ne yaptığın okunmaz.'
              : 'Kapalı. Açarsan koç hangi uygulamada ne kadar kaldığını gün gün, etütte ve oturumda görür. Ayarlar\'da Koçum\'a "Kullanım erişimi" ver.'),
          isThreeLine: true,
          trailing: izin
              ? null
              : FilledButton.tonal(
                  onPressed: () {
                    setState(() => _ayaraGitti = true);
                    ref.read(ekranSuresiKaynagiProvider).izinAc();
                  },
                  child: const Text('Aç'),
                ),
        ),
        if (bugun != null)
          Padding(
            key: const Key('ekran-bugun'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text('Bugün ${ekranSureMetni(bugun.toplamDk)}'
                '${bugun.uygulamalar.isEmpty ? '' : ': ${bugun.uygulamalar.take(3).map((u) => '${u.ad} ${ekranSureMetni(u.dk)}').join(', ')}'}'),
          ),
        if (!izin && !yardim)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(key: const Key('ekran-yardim-ac'), onPressed: () => setState(() => _yardimAcik = true), child: const Text('Açılmıyor mu?')),
          ),
        if (yardim)
          Padding(
            key: const Key('ekran-izin-yardim'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('İzin hâlâ kapalı. Düğme gri ya da "kısıtlanmış ayar" uyarısı çıkıyorsa Android, mağaza dışından kurulan '
                  'uygulamalarda bu izni kilitliyor. Şöyle açılır:'),
              const SizedBox(height: 8),
              const Text('1. Kullanım erişimi listesinde Koçum\'a bir kez dokun; uyarı çıkarsa kapat.\n'
                  '2. Aşağıdaki "Uygulama bilgisi"ne bas.\n'
                  '3. Sağ üstteki üç noktadan "Kısıtlanmış ayarlara izin ver"i seç (adı telefona göre biraz değişebilir).\n'
                  '4. Geri gelip "Aç"a bas ve Koçum\'u aç.'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('ekran-uygulama-bilgisi'),
                onPressed: () => ref.read(ekranSuresiKaynagiProvider).uygulamaBilgisiAc(),
                icon: const Icon(Icons.info_outline_rounded),
                label: const Text('Uygulama bilgisi'),
              ),
            ]),
          ),
      ]),
    );
  }
}
