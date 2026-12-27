import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../../core/di/core_providers.dart';
import '../../koc/koc_providers.dart';
import '../../koc/presentation/koc_mesaj_ayarlari_karti.dart';
import '../../settings/domain/settings.dart';
import '../../settings/settings_providers.dart';
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/domain/takvim.dart';
import '../../takvim/takvim_providers.dart';
import '../alarm_providers.dart';
import '../alarm_servisi.dart';
import '../domain/alarm.dart';
import 'alarm_onay.dart';

/// Bildirimler ve alarmlar: telefonda neyin kapalı olduğu, deneme, alarm sesleri ve liste.
class BildirimAlarmScreen extends ConsumerStatefulWidget {
  const BildirimAlarmScreen({super.key});

  @override
  ConsumerState<BildirimAlarmScreen> createState() => _BildirimAlarmScreenState();
}

class _BildirimAlarmScreenState extends ConsumerState<BildirimAlarmScreen> {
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

  void _soyle(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s)));

  Future<void> _duzelt(SaglikMaddesi m) async {
    if (m.tur == 'bildirim' && await ref.read(reminderServiceProvider).requestPermission()) {
      ref.invalidate(bildirimSagligiProvider);
      await ref.read(kocYenidenPlanlaProvider)();
      // İzin verilmişti ama bir tür kapalıydı: onu ancak telefonun sayfası açar.
      if ((await ref.read(alarmServisiProvider).durum())?.kapaliKanallar.isEmpty ?? true) return;
    }
    if (!await ref.read(alarmServisiProvider).ayarAc(m.tur) && mounted) _soyle('Sayfa açılamadı. Telefonun Ayarlar > Uygulamalar > Koçum bölümüne bak.');
  }

  Future<void> _bildirimDene() async {
    final r = ref.read(reminderServiceProvider);
    if (!await r.requestPermission()) {
      ref.invalidate(bildirimSagligiProvider);
      if (mounted) _soyle('Bildirim izni kapalı. Yukarıdaki "Düzelt" ile aç.');
      return;
    }
    await r.showTest();
    ref.invalidate(bildirimSagligiProvider);
    if (mounted) _soyle('Gönderildi. Ekranın üstünden aşağı kaydırınca görünmeli.');
  }

  AlarmCalisi _ornek(AlarmSesi ses, DateTime t) =>
      AlarmCalisi(zaman: t, alarmId: 'deneme', baslik: '5 dakika sonra: Akşam etüdü', metin: 'Türev testi. Otur, çalış!', ses: ses);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saglik = ref.watch(bildirimSagligiProvider).value;
    final a = ref.watch(alarmAyarlariProvider).value ?? const AlarmAyarlari();
    final alarmlar = ref.watch(alarmlarProvider).value ?? const <Alarm>[];
    final takvim = ref.watch(takvimProvider).value ?? const <TakvimKalemi>[];
    final planlar = ref.watch(oturumPlanlariProvider).value ?? const <OturumPlani>[];
    final simdi = ref.watch(clockProvider)();
    final kurulu = [for (final x in alarmlar) if (x.durum != AlarmDurumu.bekliyor && (x.zaman == null || x.zaman!.isAfter(simdi))) x];
    final servis = ref.read(alarmServisiProvider);
    Future<void> yaz(AlarmAyarlari y) => ref.read(alarmAyarlariProvider.notifier).guncelle(y);
    final etutsuz = [
      for (final k in takvim)
        if (k.tur == TakvimTuru.etut && !alarmlar.any((x) => x.anahtar == 'etut:${k.id}')) k,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Bildirimler ve alarmlar')),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _alarmEkle(context), icon: const Icon(Icons.alarm_add_rounded), label: const Text('Alarm')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        _SaglikKarti(saglik: saglik, alarmVar: kurulu.isNotEmpty, duzelt: _duzelt),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton.icon(key: const Key('bildirim-dene'), onPressed: _bildirimDene, icon: const Icon(Icons.notifications_active_outlined), label: const Text('Bildirim dene'))),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('alarm-dene'),
              onPressed: () => servis.dene(_ornek(a.ses, simdi), a),
              icon: const Icon(Icons.alarm_rounded),
              label: const Text('Alarmı dene'),
            ),
          ),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () async {
              // Gerçek yol: uygulama kapalıyken telefonun alarm kurucusu çalıştırır.
              await ref.read(alarmDeposuProvider).ekle(zaman: DateTime.now().add(const Duration(minutes: 1)), metin: 'Deneme alarmı');
              await ref.read(alarmlariKurProvider)();
              if (mounted) _soyle('1 dakika sonra çalacak. Uygulamayı kapatıp ekranı kilitleyerek dene.');
            },
            child: const Text('1 dakika sonra çalsın (uygulamayı kapatıp dene)'),
          ),
        ),
        const _Baslik('Alarmlar'),
        const AlarmOnayCubugu(),
        if (saglik?.susBitis != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.alarm_off_rounded),
            title: const Text('Alarmlar bugün susturuldu'),
            trailing: TextButton(
              onPressed: () async {
                await servis.bugunSus(false);
                ref.invalidate(bildirimSagligiProvider);
              },
              child: const Text('Aç'),
            ),
          ),
        if (kurulu.isEmpty && etutsuz.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Kurulu alarm yok. Takvime etüt eklediğinde ya da çalışma planladığında alarmı hazırlanır, sana Evet/Hayır sorulur.', style: theme.textTheme.bodyMedium),
          ),
        for (final x in kurulu)
          if (alarmMetni(x, takvim, planlar) case final m?)
            ListTile(
              key: ValueKey('alarm-${x.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(m),
              subtitle: Text('${x.anahtar == null ? '' : '${a.onceDk} dakika önce · '}${(x.ses ?? a.ses).ad}'),
              onTap: () => _sesSec(context, x.ses ?? a.ses, (s) async {
                await ref.read(alarmDeposuProvider).guncelle(x.id, ses: () => s);
                await ref.read(alarmlariKurProvider)();
              }),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Switch(
                  value: x.durum == AlarmDurumu.acik,
                  onChanged: (v) async {
                    await ref.read(alarmDeposuProvider).guncelle(x.id, durum: v ? AlarmDurumu.acik : AlarmDurumu.kapali);
                    await ref.read(alarmlariKurProvider)();
                  },
                ),
                IconButton(
                  tooltip: 'Alarmı sil',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () async {
                    await ref.read(alarmDeposuProvider).cevapla([x], false);
                    await ref.read(alarmlariKurProvider)();
                  },
                ),
              ]),
            ),
        for (final k in etutsuz)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${gunlerMetni(k.gunler)} ${saatMetni(k.baslangicDk)} ${k.baslik}'),
            subtitle: const Text('Alarmı yok; yalnız bildirim gelir'),
            trailing: TextButton(
              onPressed: () async {
                await ref.read(alarmDeposuProvider).ekle(anahtar: 'etut:${k.id}');
                await ref.read(alarmlariKurProvider)();
              },
              child: const Text('Alarm kur'),
            ),
          ),
        const _Baslik('Alarm sesi'),
        Card(
          child: Column(children: [
            RadioGroup<AlarmSesi>(
              groupValue: a.ses,
              onChanged: (s) {
                if (s != null) yaz(a.copyWith(ses: s));
              },
              child: Column(children: [
                for (final s in AlarmSesi.values)
                  RadioListTile<AlarmSesi>(
                    key: ValueKey('ses-${s.anahtar}'),
                    dense: true,
                    value: s,
                    title: Text(s.ad),
                    secondary: IconButton(tooltip: 'Dinle', icon: const Icon(Icons.play_arrow_rounded), onPressed: () => servis.dene(_ornek(s, simdi), a)),
                  ),
              ]),
            ),
            TextButton.icon(onPressed: servis.durdur, icon: const Icon(Icons.stop_rounded), label: const Text('Durdur')),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(children: [
            SwitchListTile(title: const Text('Sesli'), subtitle: const Text('Kapalıyken alarm yalnız titrer'), value: a.sesli, onChanged: (v) => yaz(a.copyWith(sesli: v))),
            SwitchListTile(title: const Text('Titreşim'), value: a.titresim, onChanged: (v) => yaz(a.copyWith(titresim: v))),
            SwitchListTile(
              title: const Text('Telefon sessizdeyken de ses çıkar'),
              subtitle: const Text('Derste sorun olmasın diye kapalı gelir'),
              value: a.sessizdeCal,
              onChanged: (v) => yaz(a.copyWith(sessizdeCal: v)),
            ),
            ListTile(
              title: const Text('En uzun çalma süresi'),
              subtitle: const Text('Kapatmazsan kendiliğinden susar'),
              trailing: _secim<int>(a.sureSn, const [15, 30, 45, 60, 120], (s) => '$s sn', (v) => yaz(a.copyWith(sureSn: v))),
            ),
            ListTile(
              title: Text(a.susuyor(simdi) ? 'Bütün alarmlar susuyor' : 'Bütün alarmları sustur'),
              subtitle: a.susuyor(simdi) ? Text('${gunAnahtariYaz(a.susBitis!)} gününe kadar') : const Text('Sınav haftası, tatil için'),
              trailing: a.susuyor(simdi)
                  ? TextButton(onPressed: () => yaz(a.copyWith(susBitis: () => null)), child: const Text('Aç'))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final g in const [1, 7]) TextButton(onPressed: () => yaz(a.copyWith(susBitis: () => DateTime(simdi.year, simdi.month, simdi.day + g))), child: Text(g == 1 ? 'Bugün' : '1 hafta')),
                    ]),
            ),
          ]),
        ),
        const _Baslik('Hatırlatmalar'),
        Card(
          child: Column(children: [
            SwitchListTile(
              title: const Text('Çalışma saatinden önce bildirim'),
              subtitle: const Text('O saatte ne yapacağını yazar. Alarmı açık olan saatte alarm çalar.'),
              value: a.hatirlat,
              onChanged: (v) => yaz(a.copyWith(hatirlat: v)),
            ),
            ListTile(title: const Text('Kaç dakika önce'), trailing: _secim<int>(a.onceDk, const [0, 5, 10, 15, 30], (s) => s == 0 ? 'Tam saatinde' : '$s dk', (v) => yaz(a.copyWith(onceDk: v)))),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              title: const Text('Ödev ve görev hatırlatma saati'),
              subtitle: const Text('Başlangıç günü, bitişe 7, 3, 1 gün kala ve son gün'),
              trailing: Text(saatMetni(a.odevDk), style: theme.textTheme.titleMedium),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: a.odevDk ~/ 60, minute: a.odevDk % 60));
                if (t != null) await yaz(a.copyWith(odevDk: t.hour * 60 + t.minute));
              },
            ),
            if (ref.watch(settingsProvider).value case final s?) ...[
              const Divider(indent: 16, endIndent: 16),
              _gunluk('Tekrar zamanı', 'Tekrar bekleyen soruları her gün hatırlat', s.reviewReminder, s.reviewTime, (acik, t) => s.copyWith(reviewReminder: acik, reviewTime: t)),
              _gunluk('Günlük çalışma', 'Her gün çalışmaya başlamayı hatırlat', s.studyReminder, s.studyTime, (acik, t) => s.copyWith(studyReminder: acik, studyTime: t)),
            ],
          ]),
        ),
        const _Baslik('Koçun soruları'),
        const KocMesajAyarlariKarti(),
        if (saglik != null && saglik.kayit.isNotEmpty) ...[
          const _Baslik('Son alarmlar'),
          for (final k in saglik.kayit.take(8))
            Text('${k.zaman.day}.${k.zaman.month} ${saatMetni(k.zaman.hour * 60 + k.zaman.minute)}  ${k.baslik}: ${k.ne}', style: theme.textTheme.bodySmall),
        ],
      ]),
    );
  }

  /// Her gün seçilen saatte gelen hatırlatma: anahtar + saat.
  Widget _gunluk(String baslik, String alt, bool acik, TimeOfDay saat, AppSettings Function(bool, TimeOfDay) yeni) {
    Future<void> degistir(bool a, TimeOfDay t) async {
      if (a) await ref.read(reminderServiceProvider).requestPermission();
      try {
        await ref.read(settingsProvider.notifier).change(yeni(a, t));
      } on Exception catch (_) {
        if (mounted) _soyle('Hatırlatma kurulamadı.');
      }
    }

    return SwitchListTile(
      title: Text(baslik),
      subtitle: Row(children: [
        Expanded(child: Text(alt)),
        if (acik)
          TextButton(
            onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: saat, helpText: 'Hatırlatma saati');
              if (t != null) await degistir(true, t);
            },
            child: Text(saat.format(context)),
          ),
      ]),
      value: acik,
      onChanged: (v) => degistir(v, saat),
    );
  }

  Widget _secim<T>(T deger, List<T> l, String Function(T) ad, ValueChanged<T> sec) => DropdownButton<T>(
        value: deger,
        items: [for (final x in {...l, deger}) DropdownMenuItem(value: x, child: Text(ad(x)))],
        onChanged: (v) {
          if (v != null) sec(v);
        },
      );

  Future<void> _sesSec(BuildContext context, AlarmSesi simdiki, Future<void> Function(AlarmSesi) sec) async {
    final s = await showModalBottomSheet<AlarmSesi>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final s in AlarmSesi.values) ListTile(dense: true, selected: s == simdiki, title: Text(s.ad), onTap: () => Navigator.pop(c, s)),
        ]),
      ),
    );
    if (s != null) await sec(s);
  }

  Future<void> _alarmEkle(BuildContext context) async {
    final metin = TextEditingController();
    final now = ref.read(clockProvider)();
    var saat = TimeOfDay(hour: (now.hour + 1) % 24, minute: 0);
    var gunler = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Yeni alarm'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule_rounded),
                label: Text(saat.format(c)),
                onPressed: () async {
                  final t = await showTimePicker(context: c, initialTime: saat);
                  if (t != null) set(() => saat = t);
                },
              ),
              TextField(controller: metin, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Ne için? (isteğe bağlı)')),
              const SizedBox(height: 12),
              Wrap(spacing: 4, children: [
                for (var g = 1; g <= 7; g++)
                  FilterChip(label: Text(gunKisaAdlari[g - 1]), selected: gunler & (1 << (g - 1)) != 0, onSelected: (on) => set(() => gunler ^= 1 << (g - 1))),
              ]),
              const SizedBox(height: 4),
              const Text('Gün seçmezsen bir kez çalar.'),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kur')),
          ],
        ),
      ),
    );
    final ne = metin.text;
    WidgetsBinding.instance.addPostFrameCallback((_) => metin.dispose());
    if (ok != true) return;
    var t = DateTime(now.year, now.month, now.day, saat.hour, saat.minute);
    if (!t.isAfter(now)) t = DateTime(now.year, now.month, now.day + 1, saat.hour, saat.minute);
    await ref.read(alarmDeposuProvider).ekle(zaman: gunler == 0 ? t : null, gunler: gunler, dk: saat.hour * 60 + saat.minute, metin: ne);
    await ref.read(alarmlariKurProvider)();
  }
}

class _Baslik extends StatelessWidget {
  const _Baslik(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// "Neden bildirim gelmiyor": kapalı olanlar ve açma düğmeleri.
class _SaglikKarti extends StatelessWidget {
  const _SaglikKarti({required this.saglik, required this.alarmVar, required this.duzelt});
  final BildirimSagligi? saglik;
  final bool alarmVar;
  final Future<void> Function(SaglikMaddesi) duzelt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = saglik;
    if (s == null) return const SizedBox.shrink();
    final l = saglikMaddeleri(s, alarmVar: alarmVar);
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
              trailing: TextButton(key: ValueKey('duzelt-${m.tur}'), onPressed: () => duzelt(m), child: const Text('Düzelt')),
            ),
          if (s.rahatsizEtme) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Rahatsız Etme açık: bildirimler sessiz gelir, alarmlar telefonun istisnalarına göre çalar.', style: theme.textTheme.bodySmall)),
          if (not != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Yine de gelmezse: $not', style: theme.textTheme.bodySmall)),
        ]),
      ),
    );
  }
}
