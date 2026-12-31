import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../alarm/presentation/bildirim_sagligi_karti.dart';
import '../../ekran/domain/ekran_suresi.dart';
import '../../ekran/ekran_providers.dart';
import '../../koc/domain/koc_mesaj_ayarlari.dart';
import '../../koc/koc_providers.dart' show kocMesajAyarlariProvider;
import '../../takvim/domain/takvim.dart';
import '../../takvim/presentation/saat_eksik_karti.dart' show saatEkle;
import '../../takvim/takvim_providers.dart';
import '../domain/nobet.dart';
import '../nobet_providers.dart';

/// Odak modu ve telefon nöbeti: çalışma saatinde ve ödev bitene kadar telefonu bıraktıran uyarı.
class NobetScreen extends ConsumerStatefulWidget {
  const NobetScreen({super.key});

  @override
  ConsumerState<NobetScreen> createState() => _NobetScreenState();
}

class _NobetScreenState extends ConsumerState<NobetScreen> {
  late final AppLifecycleListener _donus = AppLifecycleListener(onResume: () => ref.invalidate(nobetDurumuProvider));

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

  void _soyle(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));

  /// Son günlerde kullanılan uygulamalardan seçilir; vazgeçilirse null. Bir uygulama hem serbest hem
  /// engelli olamaz ([cikar]).
  Future<Map<String, String>?> _uygulamaSec(String baslik, Map<String, String> eski, {Set<String> cikar = const {}}) async {
    final simdi = ref.read(clockProvider)();
    final l = await ref.read(ekranSuresiKaynagiProvider).kullanim(simdi.subtract(const Duration(days: 6)), simdi);
    if (!mounted) return null;
    if (l == null) {
      _soyle('Uygulama listesi için önce "Kullanım erişimi" iznini ver.');
      return null;
    }
    final adlar = {...eski, for (final UygulamaSuresi u in l) if (u.paket != null && !cikar.contains(u.paket)) u.paket!: u.ad};
    final secili = {...eski.keys};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(baslik),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              for (final e in adlar.entries)
                CheckboxListTile(
                  dense: true,
                  title: Text(e.value),
                  value: secili.contains(e.key),
                  onChanged: (v) => setS(() => v == true ? secili.add(e.key) : secili.remove(e.key)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    return ok == true ? {for (final p in secili) p: adlar[p]!} : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soluk = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final a = ref.watch(nobetAyariProvider).value ?? const NobetAyari();
    final d = ref.watch(nobetDurumuProvider).value;
    final takvim = ref.watch(takvimProvider).value ?? const <TakvimKalemi>[];
    final mesaj = ref.watch(kocMesajAyarlariProvider).value ?? const KocMesajAyarlari();
    String haftaSonu(int gun) => '${saatMetni(haftaSonuBaslangici(a, takvim, mesaj, gun))}–${saatMetni(odakHaftaSonuBitisi)}';
    Future<void> yaz(NobetAyari y) => ref.read(nobetAyariProvider.notifier).guncelle(y);
    // Odak saati sürerken kapatılamaz ve listeden uygulama çıkarılamaz.
    final kilitli = odakSuruyor(ayar: a, mesaj: mesaj, takvim: takvim, simdi: ref.read(clockProvider)());
    Widget izin(String anahtar, String ad, String alt, bool verildi, VoidCallback ac) => ListTile(
          key: Key(anahtar),
          leading: Icon(verildi ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded, color: verildi ? theme.colorScheme.primary : theme.colorScheme.error),
          title: Text(ad),
          subtitle: Text(alt),
          trailing: verildi ? null : TextButton(onPressed: ac, child: const Text('Aç')),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Odak modu ve telefon nöbeti')),
      body: ListView(key: const Key('nobet-ekrani'), padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        Card(
          child: Column(children: [
            SwitchListTile(
              key: const Key('odak-acik'),
              title: const Text('Odak modu'),
              subtitle: const Text('Ders, etüt ve DYK saatlerinde kendi açılır, teneffüste kapanır. Seçtiğin uygulamaları her açılışta kapatır. Sessizdir; aramalara ve WhatsApp\'a dokunmaz'),
              value: a.odak,
              onChanged: kilitli ? null : (v) => yaz(a.copyWith(odak: v)),
            ),
            if (kilitli)
              const ListTile(key: Key('odak-kilitli'), leading: Icon(Icons.lock_outline_rounded), title: Text('Odak saati sürüyor'), subtitle: Text('Bitene kadar kapatılamaz ve uygulama çıkarılamaz')),
            ListTile(
              key: const Key('odak-uygulamalar'),
              enabled: a.odak,
              title: const Text('Kapatılacak uygulamalar'),
              subtitle: Text(
                a.engelli.isEmpty ? 'Daha seçmedin. Seçene kadar hiçbir uygulama kapanmaz' : a.engelli.values.join(', '),
                style: a.engelli.isEmpty && a.odak ? TextStyle(color: theme.colorScheme.error) : null,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final s = await _uygulamaSec('Kapatılacak uygulamalar', a.engelli, cikar: {...a.izinli.keys, ...odaktaHepAcik});
                if (s != null) await yaz(a.copyWith(engelli: kilitli ? {...a.engelli, ...s} : s));
              },
            ),
            SwitchListTile(
              key: const Key('odak-hafta-sonu'),
              title: const Text('Hafta sonu sabahı'),
              subtitle: Text('Cumartesi ${haftaSonu(6)}, pazar ${haftaSonu(7)}'),
              value: a.haftaSonu,
              onChanged: a.odak && !kilitli ? (v) => yaz(a.copyWith(haftaSonu: v)) : null,
            ),
            if (a.odak && a.haftaSonu)
              ListTile(
                key: const Key('odak-hafta-sonu-bas'),
                title: const Text('Hafta sonu başlangıcı'),
                subtitle: Text(a.haftaSonuBas == null ? 'Uyanma saatine göre. Değiştirmek için dokun' : 'Senin seçtiğin saat'),
                trailing: Text(saatMetni(haftaSonuBaslangici(a, takvim, mesaj, 6)), style: theme.textTheme.titleMedium),
                enabled: !kilitli,
                onTap: () async {
                  final b = haftaSonuBaslangici(a, takvim, mesaj, 6);
                  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: b ~/ 60, minute: b % 60));
                  if (t == null || !mounted) return;
                  final dk = t.hour * 60 + t.minute;
                  if (dk >= odakHaftaSonuBitisi) return _soyle('12:00\'den önce bir saat seç.');
                  await yaz(a.copyWith(haftaSonuBas: dk));
                },
              ),
            for (final (b, n) in [for (final e in odakGunleri(takvim).entries) (e.key, e.value)])
              ListTile(
                key: Key('odak-${b.name}'),
                enabled: a.odak,
                title: Text(n > 0 ? '${b.ad} saatleri' : '${b.ad} saatlerin takvimde yok'),
                subtitle: Text(n > 0 ? 'Haftada $n gün, takvimden alınır' : 'Varsa ekle, odak modu o saatlerde de açılsın'),
                trailing: TextButton(
                  onPressed: () => n > 0
                      ? context.push(AppRoutes.takvim)
                      : saatEkle(context, ref, b),
                  child: Text(n > 0 ? 'Gör' : 'Ekle'),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        Text('Sen telefonu bırakana kadar sürekli titreşim, bildirim ve flaşla uyarır. Ekranı kapatınca ya da Koçum\'u açınca susar. Uygulama kapalıyken de çalışır, token harcamaz.', style: soluk),
        const SizedBox(height: 8),
        Card(
          child: Column(children: [
            SwitchListTile(key: const Key('nobet-acik'), title: const Text('Telefon nöbeti'), value: a.acik, onChanged: (v) => yaz(a.copyWith(acik: v))),
            SwitchListTile(
              title: const Text('Çalışma saatlerinde'),
              subtitle: Text(a.odak ? 'Koçla kararlaştırdığın saatler. Etütte odak modu sessizce çalışır' : 'Takvimdeki etütler ve koçla kararlaştırdığın saatler'),
              value: a.calisma,
              onChanged: a.acik ? (v) => yaz(a.copyWith(calisma: v)) : null,
            ),
            SwitchListTile(
              title: const Text('Ödev bitene kadar'),
              subtitle: Text('Teslimi bugün ya da yarın olan ödev. Okuldan ${nobetOkulArasi ~/ 60} saat sonra, tatilde ${saatMetni(nobetTatilBaslangici)}\'de başlar; ödevi işaretleyince durur'),
              value: a.odev,
              onChanged: a.acik ? (v) => yaz(a.copyWith(odev: v)) : null,
            ),
            SwitchListTile(title: const Text('Sürekli titresin'), subtitle: const Text('Telefonu bırakana kadar; sessizde ve pil tasarrufunda da'), value: a.titresim, onChanged: a.acik ? (v) => yaz(a.copyWith(titresim: v)) : null),
            SwitchListTile(title: const Text('Flaş yanıp sönsün'), subtitle: const Text('Saniyede bir'), value: a.flas, onChanged: a.acik ? (v) => yaz(a.copyWith(flas: v)) : null),
            ListTile(
              key: const Key('nobet-uygulamalar'),
              title: const Text('Serbest uygulamalar'),
              subtitle: Text(a.izinli.isEmpty ? 'Koçum, telefon, saat ve kamera hep serbest' : 'Koçum, telefon, saat, kamera ve ${a.izinli.values.join(', ')}'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final s = await _uygulamaSec('Nöbette serbest uygulamalar', a.izinli, cikar: a.engelli.keys.toSet());
                if (s != null) await yaz(a.copyWith(izinli: s));
              },
            ),
          ]),
        ),
        if (d?.araBitis case final s?)
          Card(
            child: ListTile(
              title: Text('${saatMetni(s.hour * 60 + s.minute)}\'e kadar ara verdin'),
              trailing: TextButton(
                onPressed: () async {
                  await ref.read(nobetServisiProvider).araBitir();
                  ref.invalidate(nobetDurumuProvider);
                },
                child: const Text('Arayı bitir'),
              ),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('nobet-dene'),
          onPressed: () => ref.read(nobetServisiProvider).dene(a),
          icon: const Icon(Icons.flash_on_rounded),
          label: const Text('20 saniye dene'),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(4, 18, 0, 4), child: Text('Senin vereceğin izinler', style: theme.textTheme.titleMedium)),
        if (d != null)
          Card(
            child: Column(children: [
              izin('nobet-izin-kullanim', 'Kullanım erişimi', 'Hangi uygulamada olduğunu görmek için. Yoksa flaş, tam sayfa ve uygulama kapatma çalışmaz.', d.kullanim, () => ref.read(ekranSuresiKaynagiProvider).izinAc()),
              izin('nobet-izin-ustte', 'Diğer uygulamaların üzerinde göster', 'Tam sayfa uyarı ve uygulamadan çıkarmak için.', d.ustte, () => ref.read(nobetServisiProvider).ustteIzniAc()),
            ]),
          ),
        const SizedBox(height: 8),
        const BildirimSagligiKarti(),
      ]),
    );
  }
}
