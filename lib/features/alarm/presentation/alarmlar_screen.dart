import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../takvim/takvim_providers.dart';
import '../alarm_providers.dart';
import '../domain/alarm.dart';
import 'alarm_duzenle.dart';
import 'alarm_onay.dart';
import 'alarm_parcalari.dart';
import 'bildirim_sagligi_karti.dart';

/// Alarmlar: baştan iki alarm (Ders, Uyanma), ikisinin de sesi yoktur. Yenisi ve kendi ses dosyası
/// buradan eklenir.
class AlarmlarScreen extends ConsumerStatefulWidget {
  const AlarmlarScreen({super.key});

  @override
  ConsumerState<AlarmlarScreen> createState() => _AlarmlarScreenState();
}

class _AlarmlarScreenState extends ConsumerState<AlarmlarScreen> {
  @override
  void initState() {
    super.initState();
    ref.read(alarmDeposuProvider).varsayilaniKur().ignore();
  }

  Future<void> _durum(Alarm a, bool acik) async {
    final depo = ref.read(alarmDeposuProvider);
    // Saati geçmiş tek seferlik alarm yeniden açılınca önce saati seçilir.
    if (acik && a.zaman != null && !a.zaman!.isAfter(ref.read(clockProvider)())) return alarmDuzenle(context, alarm: a);
    await depo.guncelle(a.id, durum: acik ? AlarmDurumu.acik : AlarmDurumu.kapali);
    await ref.read(alarmlariKurProvider)();
  }

  Future<void> _sesSec(Alarm a, String simdiki) async {
    final s = await alarmSesiSec(context, simdiki: simdiki);
    if (s == null) return;
    await ref.read(alarmDeposuProvider).guncelle(a.id, ses: () => s);
    await ref.read(alarmlariKurProvider)();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ayar = ref.watch(alarmAyarlariProvider).value ?? const AlarmAyarlari();
    final saglik = ref.watch(bildirimSagligiProvider).value;
    final hepsi = ref.watch(alarmlarProvider).value ?? const <Alarm>[];
    final dosyalar = ref.watch(alarmSesleriProvider).value ?? const <AlarmSesDosyasi>[];
    final simdi = ref.watch(clockProvider)();
    final servis = ref.read(alarmServisiProvider);
    Future<void> yaz(AlarmAyarlari y) => ref.read(alarmAyarlariProvider.notifier).guncelle(y);
    // Varsayılan uyanma alarmı önce; çalışma saatine bağlı olanlar Ders alarmının içindedir.
    final kendi = [for (final a in hepsi) if (a.anahtar == null && a.durum != AlarmDurumu.bekliyor) a]
      ..sort((a, b) => (a.id == uyanmaAlarmId ? 0 : 1).compareTo(b.id == uyanmaAlarmId ? 0 : 1));
    final dersAcikSayisi = hepsi.where((a) => a.anahtar != null && a.durum == AlarmDurumu.acik).length;

    Widget kendiAlarm(Alarm a) {
      final ses = alarmSesi(a, hepsi, ayar);
      final acik = a.durum == AlarmDurumu.acik;
      final dk = a.zaman != null ? a.zaman!.hour * 60 + a.zaman!.minute : a.dk;
      final ne = a.zaman != null ? 'Bir kez, ${a.zaman!.day}.${a.zaman!.month} ${gunAdlari[a.zaman!.weekday - 1]}' : gunlerMetni(a.gunler);
      return Card(
        key: ValueKey('alarm-${a.id}'),
        child: Column(children: [
          ListTile(
            leading: ToneIcon(a.tur == AlarmTuru.uyanma ? Icons.wb_twilight_rounded : a.tur == AlarmTuru.ders ? Icons.school_outlined : Icons.alarm_rounded,
                color: a.tur == AlarmTuru.uyanma ? KocumColors.amber : KocumColors.blue),
            title: Row(children: [
              Text(saatMetni(dk), style: theme.textTheme.headlineSmall?.copyWith(color: acik ? null : theme.colorScheme.onSurfaceVariant)),
              const SizedBox(width: 10),
              Expanded(child: Text(a.metin.isEmpty ? a.tur.ad : a.metin, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
            subtitle: Text('${a.metin.isEmpty ? '' : '${a.tur.ad} · '}$ne\n${sesAdi(ses, dosyalar)}'),
            isThreeLine: true,
            trailing: Switch(value: acik, onChanged: (v) => _durum(a, v)),
            onTap: () => alarmDuzenle(context, alarm: a),
          ),
          if (acik && a.tur == AlarmTuru.uyanma && ses == sesYok) SessizUyari(sesEkle: () => _sesSec(a, ses)),
        ]),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Alarmlar')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('alarm-ekle'),
        onPressed: () => alarmDuzenle(context),
        icon: const Icon(Icons.alarm_add_rounded),
        label: const Text('Alarm ekle'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        const BildirimSagligiKarti(alarmVar: true, yalnizSorun: true),
        const AlarmOnayCubugu(),
        if (saglik?.susBitis != null || ayar.susuyor(simdi))
          Card(
            child: ListTile(
              leading: const Icon(Icons.alarm_off_rounded),
              title: Text(ayar.susuyor(simdi) ? 'Bütün alarmlar ${ayar.susBitis!.day}.${ayar.susBitis!.month} gününe kadar susuyor' : 'Alarmlar bugün susturuldu'),
              trailing: TextButton(
                onPressed: () async {
                  await servis.bugunSus(false);
                  if (ayar.susBitis != null) await yaz(ayar.copyWith(susBitis: () => null));
                  ref.invalidate(bildirimSagligiProvider);
                },
                child: const Text('Aç'),
              ),
            ),
          ),
        Card(
          key: const Key('ders-alarmi'),
          child: ListTile(
            leading: const ToneIcon(Icons.school_outlined, color: KocumColors.blue),
            title: const Text('Ders alarmı'),
            subtitle: Text('Çalışma saatinden ${ayar.onceDk == 0 ? 'tam başlarken' : '${ayar.onceDk} dk önce'}'
                '${ayar.dersAcik ? ' · ${dersAcikSayisi == 0 ? 'kurulu saat yok' : '$dersAcikSayisi saat kurulu'}' : ''}\n${sesAdi(ayar.ses, dosyalar)}'),
            isThreeLine: true,
            trailing: Switch(value: ayar.dersAcik, onChanged: (v) => yaz(ayar.copyWith(dersAcik: v))),
            onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const DersAlarmiScreen())),
          ),
        ),
        for (final a in kendi) kendiAlarm(a),
        const AlarmBasligi('Nasıl çalsın'),
        Card(
          child: Column(children: [
            SwitchListTile(title: const Text('Telefon titresin'), value: ayar.titresim, onChanged: (v) => yaz(ayar.copyWith(titresim: v))),
            SwitchListTile(
              key: const Key('alarm-flas'),
              title: const Text('Flaş yansın'),
              subtitle: Text(saglik != null && !saglik.flasVar ? 'Bu telefonda flaş bulunamadı' : 'Arka kameranın ışığı saniyede bir yanıp söner'),
              value: ayar.flas,
              onChanged: (v) => yaz(ayar.copyWith(flas: v)),
            ),
            SwitchListTile(
              title: const Text('Telefon sessizdeyken de ses çıkar'),
              subtitle: const Text('Derste sorun olmasın diye kapalı gelir. Uyanma alarmının sesi hep çalar.'),
              value: ayar.sessizdeCal,
              onChanged: (v) => yaz(ayar.copyWith(sessizdeCal: v)),
            ),
            ListTile(
              title: const Text('En uzun çalma süresi'),
              subtitle: const Text('Uyanma alarmı 5 dakika çalar'),
              trailing: DropdownButton<int>(
                value: ayar.sureSn,
                items: [for (final x in {15, 30, 45, 60, 120, ayar.sureSn}) DropdownMenuItem(value: x, child: Text('$x sn'))],
                onChanged: (v) {
                  if (v != null) yaz(ayar.copyWith(sureSn: v));
                },
              ),
            ),
            if (!ayar.susuyor(simdi))
              ListTile(
                title: const Text('Bütün alarmları sustur'),
                subtitle: const Text('Uyanma alarmı da susar'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final g in const [1, 7])
                    TextButton(onPressed: () => yaz(ayar.copyWith(susBitis: () => DateTime(simdi.year, simdi.month, simdi.day + g))), child: Text(g == 1 ? 'Bugün' : '1 hafta')),
                ]),
              ),
            ListTile(
              key: const Key('alarm-bir-dk'),
              title: const Text('1 dakika sonra dene'),
              subtitle: const Text('Uygulamayı kapatıp ekranı kilitle'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                await ref.read(alarmDeposuProvider).ekle(zaman: DateTime.now().add(const Duration(minutes: 1)), metin: 'Deneme alarmı');
                await ref.read(alarmlariKurProvider)();
                messenger.showSnackBar(const SnackBar(content: Text('1 dakika sonra çalacak. Uygulamayı kapatıp ekranı kilitleyerek dene.')));
              },
            ),
          ]),
        ),
        if (saglik != null && saglik.kayit.isNotEmpty) ...[
          const AlarmBasligi('Son alarmlar'),
          for (final k in saglik.kayit.take(8))
            Text('${k.zaman.day}.${k.zaman.month} ${saatMetni(k.zaman.hour * 60 + k.zaman.minute)}  ${k.baslik}: ${k.ne}', style: theme.textTheme.bodySmall),
        ],
      ]),
    );
  }
}

/// Ders alarmı: kaç dakika önce, sesi ve hangi çalışma saatlerinde çalacağı.
class DersAlarmiScreen extends ConsumerWidget {
  const DersAlarmiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ayar = ref.watch(alarmAyarlariProvider).value ?? const AlarmAyarlari();
    final hepsi = ref.watch(alarmlarProvider).value ?? const <Alarm>[];
    final dosyalar = ref.watch(alarmSesleriProvider).value ?? const <AlarmSesDosyasi>[];
    final takvim = ref.watch(takvimProvider).value ?? const <TakvimKalemi>[];
    final planlar = ref.watch(oturumPlanlariProvider).value ?? const <OturumPlani>[];
    Future<void> yaz(AlarmAyarlari y) => ref.read(alarmAyarlariProvider.notifier).guncelle(y);
    final depo = ref.read(alarmDeposuProvider);
    final saatler = [for (final a in hepsi) if (a.anahtar != null && a.durum != AlarmDurumu.bekliyor) a];
    final alarmsiz = [for (final k in takvim) if (k.tur == TakvimTuru.etut && !hepsi.any((x) => x.anahtar == 'etut:${k.id}')) k];
    return Scaffold(
      appBar: AppBar(title: const Text('Ders alarmı')),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)), children: [
        const AlarmOnayCubugu(),
        Card(
          child: Column(children: [
            SwitchListTile(title: const Text('Ders alarmı açık'), subtitle: const Text('Kapalıyken yalnız bildirim gelir'), value: ayar.dersAcik, onChanged: (v) => yaz(ayar.copyWith(dersAcik: v))),
            ListTile(title: const Text('Ne zaman çalsın'), trailing: OnceSecimi(ayar: ayar, yaz: yaz)),
            ListTile(
              key: const Key('ders-ses'),
              leading: Icon(ayar.ses == sesYok ? Icons.volume_off_rounded : Icons.music_note_rounded),
              title: const Text('Ses'),
              subtitle: Text(sesAdi(ayar.ses, dosyalar)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final s = await alarmSesiSec(context, simdiki: ayar.ses);
                // Ses silinmiş olabilir: ayar yeniden okunur.
                if (s == null) return;
                await depo.dersSesleriniBirak();
                await yaz((await depo.ayarOku()).copyWith(ses: s));
              },
            ),
            ListTile(leading: const Icon(Icons.play_arrow_rounded), title: const Text('Dene'), onTap: () => alarmDene(ref, AlarmTuru.ders, ayar.ses)),
          ]),
        ),
        const AlarmBasligi('Çalışma saatleri'),
        if (saatler.isEmpty && alarmsiz.isEmpty)
          Text('Takvime etüt eklediğinde ya da çalışma planladığında alarmı hazırlanır, sana küçük bir Evet / Hayır sorulur.', style: theme.textTheme.bodyMedium),
        for (final a in saatler)
          if (alarmMetni(a, takvim, planlar) case final m?)
            SwitchListTile(
              key: ValueKey('alarm-${a.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(m),
              subtitle: a.ses == null ? null : Text('Kendi sesi: ${sesAdi(a.ses!, dosyalar)}'),
              value: a.durum == AlarmDurumu.acik,
              onChanged: (v) async {
                await depo.guncelle(a.id, durum: v ? AlarmDurumu.acik : AlarmDurumu.kapali);
                await ref.read(alarmlariKurProvider)();
              },
            ),
        for (final k in alarmsiz)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${gunlerMetni(k.gunler)} ${saatMetni(k.baslangicDk)} ${k.baslik}'),
            value: false,
            onChanged: (_) async {
              await depo.ekle(anahtar: 'etut:${k.id}');
              await ref.read(alarmlariKurProvider)();
            },
          ),
      ]),
    );
  }
}
