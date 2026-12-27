import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../alarm_providers.dart';
import '../domain/alarm.dart';

/// Alarm ve bildirim sayfalarının ortak küçük parçaları.
class AlarmBasligi extends StatelessWidget {
  const AlarmBasligi(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

class OnceSecimi extends StatelessWidget {
  const OnceSecimi({super.key, required this.ayar, required this.yaz});
  final AlarmAyarlari ayar;
  final Future<void> Function(AlarmAyarlari) yaz;

  @override
  Widget build(BuildContext context) => DropdownButton<int>(
        value: ayar.onceDk,
        items: [for (final x in {0, 5, 10, 15, 30, ayar.onceDk}) DropdownMenuItem(value: x, child: Text(x == 0 ? 'Tam saatinde' : '$x dk'))],
        onChanged: (v) {
          if (v != null) yaz(ayar.copyWith(onceDk: v));
        },
      );
}

/// Alarmı hemen çalar. [yalnizSes]: ses listesindeki "Dinle" (titremez, flaş yakmaz).
Future<void> alarmDene(WidgetRef ref, AlarmTuru tur, String ses, {bool yalnizSes = false}) {
  final a = ref.read(alarmAyarlariProvider).value ?? const AlarmAyarlari();
  return ref.read(alarmServisiProvider).dene(
        alarmDosyaYolu(ref.read, AlarmCalisi(zaman: DateTime.now(), alarmId: 'deneme', baslik: yalnizSes ? 'Ses denemesi' : '${tur.ad} (deneme)', metin: 'Kapat\'a basınca susar.', ses: ses, tur: tur, sureSn: 20)),
        yalnizSes ? a.copyWith(titresim: false, flas: false, sessizdeCal: true) : a,
      );
}

/// Ses dosyasının en büyük boyu.
const enBuyukSesBayt = 30 * 1024 * 1024;

/// Telefondan ses dosyası seçtirir, kopyasını uygulamada saklar. Dönen: ses anahtarı; seçilmediyse null.
Future<String?> _sesDosyasiEkle(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  void soyle(String s) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));
  final medya = ref.read(mediaStorageProvider);
  final depo = ref.read(alarmDeposuProvider);
  final servis = ref.read(alarmServisiProvider);
  try {
    final secim = await FilePicker.platform.pickFiles(type: FileType.audio);
    final f = secim?.files.firstOrNull;
    final yol = f?.path;
    if (f == null || yol == null) return null;
    if (f.size > enBuyukSesBayt) {
      soyle('Dosya 30 MB\'tan büyük. Daha kısa bir ses seç.');
      return null;
    }
    final sakli = await medya.importFile(yol, bucket: 'alarm_sesleri');
    await medya.discardTemp(yol);
    if (!await servis.sesUygun(medya.resolve(sakli).path)) {
      await medya.delete(sakli);
      soyle('Telefon bu dosyayı çalamıyor. mp3, m4a, ogg ya da wav dene.');
      return null;
    }
    await depo.sesEkle((yol: sakli, ad: f.name));
    return '$dosyaOnEki$sakli';
  } catch (_) {
    soyle('Ses eklenemedi.');
    return null;
  }
}

/// Ses seçimi: ses yok, kendi dosyaların, hazır sesler. Seçilen anahtar döner.
Future<String?> alarmSesiSec(BuildContext context, {required String simdiki}) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.8, child: _SesListesi(simdiki: simdiki)),
    );

class _SesListesi extends ConsumerWidget {
  const _SesListesi({required this.simdiki});
  final String simdiki;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dosyalar = ref.watch(alarmSesleriProvider).value ?? const <AlarmSesDosyasi>[];
    void sec(String s) {
      ref.read(alarmServisiProvider).durdur();
      Navigator.pop(context, s);
    }

    Widget satir(String anahtar, String ad, {Widget? ek, bool dinle = true}) => ListTile(
          key: ValueKey('ses-$anahtar'),
          leading: Icon(anahtar == simdiki ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, color: anahtar == simdiki ? Theme.of(context).colorScheme.primary : null),
          title: Text(ad, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (dinle) IconButton(tooltip: 'Dinle', icon: const Icon(Icons.play_arrow_rounded), onPressed: () => alarmDene(ref, AlarmTuru.diger, anahtar, yalnizSes: true)),
            if (ek != null) ek,
          ]),
          onTap: () => sec(anahtar),
        );

    return ListView(padding: EdgeInsets.fromLTRB(8, 0, 8, 24 + altBosluk(context)), children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(child: Text('Alarm sesi', style: Theme.of(context).textTheme.titleLarge)),
          TextButton.icon(onPressed: ref.read(alarmServisiProvider).durdur, icon: const Icon(Icons.stop_rounded), label: const Text('Durdur')),
        ]),
      ),
      satir(sesYok, 'Ses yok: titrer, flaş yakar', dinle: false),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: AlarmBasligi('Kendi seslerin')),
      for (final d in dosyalar)
        satir(
          '$dosyaOnEki${d.yol}',
          d.ad,
          ek: IconButton(
            tooltip: 'Sesi sil',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Ses silinsin mi?'),
                  content: Text('"${d.ad}" uygulamadan kalkar. Onu kullanan alarmlar sessiz kalır, yalnız titreyip flaş yakar.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
                  ],
                ),
              );
              if (ok != true) return;
              final medya = ref.read(mediaStorageProvider);
              final kur = ref.read(alarmlariKurProvider);
              await ref.read(alarmDeposuProvider).sesSil(d.yol);
              ref.invalidate(alarmAyarlariProvider);
              await medya.delete(d.yol);
              await kur();
            },
          ),
        ),
      ListTile(
        key: const Key('ses-dosya-ekle'),
        leading: const Icon(Icons.audio_file_outlined),
        title: const Text('Telefondan ses dosyası ekle'),
        subtitle: const Text('Dosya uygulamaya kopyalanır, yedeğe girer'),
        onTap: () async {
          final s = await _sesDosyasiEkle(context, ref);
          if (s != null && context.mounted) sec(s);
        },
      ),
      ExpansionTile(
        title: const Text('Hazır sesler'),
        initiallyExpanded: AlarmSesi.coz(simdiki) != null,
        children: [for (final s in AlarmSesi.values) satir(s.anahtar, s.ad)],
      ),
    ]);
  }
}

/// Sesi olmayan uyanma alarmı kolay kaçar: açıkça söylenir.
class SessizUyari extends StatelessWidget {
  const SessizUyari({super.key, required this.sesEkle});
  final VoidCallback sesEkle;

  @override
  Widget build(BuildContext context) {
    final renk = KocumColors.adaptive(KocumColors.amber, Theme.of(context).brightness);
    return Padding(
      key: const Key('sessiz-uyari'),
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
      child: Row(children: [
        Icon(Icons.volume_off_rounded, size: 18, color: renk),
        const SizedBox(width: 8),
        Expanded(child: Text('Sesi yok: yalnız titrer ve flaş yakar. Uyandırmayabilir.', style: Theme.of(context).textTheme.bodySmall)),
        TextButton(onPressed: sesEkle, child: const Text('Ses seç')),
      ]),
    );
  }
}
