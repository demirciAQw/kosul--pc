import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/database/health_tables.dart';
import '../domain/saglik.dart';
import '../domain/saglik_kaynagi.dart';
import '../saglik_providers.dart';

/// Ayarlar: uyku, stres ve hareketin koçla paylaşımı. İkisi de kapalı başlar; açınca yalnız o türün
/// izni istenir. Stres Health Connect'te yoktur, ekran görüntüsüyle gelir.
class SaglikKarti extends ConsumerStatefulWidget {
  const SaglikKarti({super.key});

  @override
  ConsumerState<SaglikKarti> createState() => _SaglikKartiState();
}

class _SaglikKartiState extends ConsumerState<SaglikKarti> with WidgetsBindingObserver {
  bool _mesgul = false;

  /// İzin ekranı açıldı ama izin verilmeden dönüldü.
  bool _izinVerilmedi = false;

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(saglikDurumProvider);
  }

  Future<void> _ayar(SaglikAyari yeni, SaglikAyari eski) async {
    await ref.read(saglikAyarProvider.notifier).guncelle(yeni);
    // Kapatınca yarım kalmış istek de sürdürülmez (KocSohbetDenetleyici paylaşımı yeniden denetler).
    if (mounted && yeni.acik.length > eski.acik.length) await _izinIste(yeni);
  }

  /// Açık türlerden izni eksik olanlar için sistem ekranını açar, sonra veriyi alır.
  Future<void> _izinIste(SaglikAyari a) async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    final kaynak = ref.read(saglikKaynagiProvider);
    final esitle = ref.read(saglikEsitleProvider);
    try {
      var d = await kaynak.durum();
      if (d.hazirlik != SaglikHazirlik.hazir) return;
      final eksik = istenenTurler(a).difference(d.izinler);
      if (eksik.isNotEmpty) {
        d = await kaynak.izinIste(eksik);
        _izinVerilmedi = istenenTurler(a).difference(d.izinler).isNotEmpty;
      }
      await esitle();
    } finally {
      if (mounted) {
        ref.invalidate(saglikDurumProvider);
        setState(() => _mesgul = false);
      }
    }
  }

  Future<void> _simdiAl() async {
    if (_mesgul) return;
    setState(() => _mesgul = true);
    final oldu = await ref.read(saglikEsitleProvider)();
    if (!mounted) return;
    setState(() => _mesgul = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(oldu ? 'Alındı.' : 'Okunamadı.')));
  }

  Future<void> _ac(Future<bool> Function() ac, String hata) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await ac()) messenger.showSnackBar(SnackBar(content: Text(hata)));
  }

  @override
  Widget build(BuildContext context) {
    final kaynak = ref.watch(saglikKaynagiProvider);
    if (!kaynak.destekleniyor) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final ayar = ref.watch(saglikAyarProvider).value ?? const SaglikAyari();
    final durum = ref.watch(saglikDurumProvider).value;
    final gunler = ref.watch(saglikGunleriProvider).value ?? const <SaglikGunu>[];
    final istenen = istenenTurler(ayar);
    final eksik = durum == null ? const <SaglikTuru>{} : istenen.difference(durum.izinler);
    final hazir = durum?.hazirlik == SaglikHazirlik.hazir;
    final sinir = saglikGunAnahtari(DateTime.now().subtract(const Duration(days: 7)));
    final saatUykusu = gunler.any((g) => g.kaynak == healthSourceConnect && g.uykuVar && g.gun.compareTo(sinir) >= 0);

    Widget ara(Widget w) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: w);

    return Card(
      key: const Key('saglik-karti'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const ListTile(
          leading: Icon(Icons.bedtime_outlined),
          title: Text('Uyku, stres ve hareket'),
          subtitle: Text('Açtıkların koça gider: son 7 günün özeti her mesajınla Claude\'a gönderilir. Koç bunu yalnız planını '
              'ayarlamak için kullanır. Koça kendin söylediğin uyku bu ayardan bağımsız olarak gider. Kapatınca yeni veri gitmez; sohbette daha önce yazılanlar konuşmada kalır. Kayıtlar bu telefonda durur ve yedeğine girer.'),
          isThreeLine: true,
        ),
        SwitchListTile(
          key: const Key('saglik-hareket'),
          title: const Text('Hareket'),
          subtitle: const Text('Günlük adım ve egzersiz'),
          value: ayar.hareket,
          onChanged: _mesgul ? null : (v) => _ayar(ayar.copyWith(hareket: v), ayar),
        ),
        SwitchListTile(
          key: const Key('saglik-uyku'),
          title: const Text('Uyku ve stres'),
          subtitle: const Text('Saatinden ya da koça attığın ekran görüntüsünden'),
          value: ayar.uyku,
          onChanged: _mesgul ? null : (v) => _ayar(ayar.copyWith(uyku: v), ayar),
        ),
        if (_mesgul) const LinearProgressIndicator(),
        if (istenen.isNotEmpty && durum?.hazirlik == SaglikHazirlik.kur)
          ara(Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Bunun için Health Connect uygulaması gerekiyor.', key: Key('saglik-kur')),
            OutlinedButton(onPressed: () => _ac(kaynak.magazaAc, 'Play Store açılamadı.'), child: const Text('Kur')),
          ])),
        if (istenen.isNotEmpty && durum?.hazirlik == SaglikHazirlik.yok)
          ara(const Text('Bu telefonda Health Connect yok. Uykunu koça ekran görüntüsüyle gönderebilirsin.', key: Key('saglik-yok'))),
        if (hazir && eksik.isNotEmpty)
          ara(Column(key: const Key('saglik-izin'), crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_izinVerilmedi
                ? 'İzin verilmedi. Ekran artık açılmıyorsa Health Connect\'te Koçum\'a izni elle ver.'
                : 'Health Connect izni eksik.'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton.tonal(onPressed: _mesgul ? null : () => _izinIste(ayar), child: const Text('İzin ver')),
              if (_izinVerilmedi)
                OutlinedButton(onPressed: () => _ac(kaynak.izinAyariAc, 'Health Connect açılamadı.'), child: const Text('Health Connect\'i aç')),
            ]),
          ])),
        if (ayar.uyku && hazir && !eksik.contains(SaglikTuru.uyku) && !saatUykusu)
          ExpansionTile(
            key: const Key('saglik-saat-yardim'),
            title: const Text('Saatinin uykusu henüz gelmedi'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Huawei saat kullanıyorsan:\n'
                  '1. Huawei Sağlık\'ta Ben > Gizlilik yönetimi > Veri paylaşımı ve yetkilendirme\'yi aç (adları biraz farklı olabilir).\n'
                  '2. Listede Health Connect varsa aç ve uykuya izin ver.\n'
                  '3. Buraya dönüp "Şimdi al"a bas.\n\n'
                  'Listede yoksa uygulaman bunu desteklemiyor demektir. O zaman uyku ekranının görüntüsünü koça at, süreyi oradan okur. '
                  'Stres hep böyle gelir, çünkü Health Connect\'te stres yok.'),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => _ac(kaynak.saatUygulamasiAc, 'Huawei Sağlık bu telefonda bulunamadı.'), child: const Text('Huawei Sağlık\'ı aç')),
            ],
          ),
        if (istenen.isNotEmpty)
          ara(Wrap(spacing: 8, children: [
            if (hazir && eksik.length < istenen.length) TextButton(key: const Key('saglik-simdi-al'), onPressed: _mesgul ? null : _simdiAl, child: const Text('Şimdi al')),
            TextButton(key: const Key('saglik-kayitlar'), onPressed: () => context.push(AppRoutes.saglik), child: const Text('Kayıtları gör')),
          ]))
        else if (gunler.isNotEmpty)
          ara(TextButton(key: const Key('saglik-kayitlar'), onPressed: () => context.push(AppRoutes.saglik), child: Text('Kayıtları gör', style: theme.textTheme.labelLarge))),
      ]),
    );
  }
}
