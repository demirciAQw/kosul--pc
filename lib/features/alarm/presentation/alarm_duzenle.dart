import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../takvim/domain/takvim.dart';
import '../alarm_providers.dart';
import '../domain/alarm.dart';
import 'alarm_parcalari.dart';

/// Kendi saati olan alarmı ekler ya da düzenler: tür, saat, günler, ne için, ses.
Future<void> alarmDuzenle(BuildContext context, {Alarm? alarm}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(padding: EdgeInsets.only(bottom: altBosluk(c)), child: _Form(alarm: alarm)),
    );

class _Form extends ConsumerStatefulWidget {
  const _Form({this.alarm});
  final Alarm? alarm;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _metin = TextEditingController(text: widget.alarm?.metin ?? '');
  late AlarmTuru _tur = widget.alarm?.tur ?? AlarmTuru.uyanma;
  late int _dk;
  late int _gunler = widget.alarm?.zaman != null ? 0 : widget.alarm?.gunler ?? 0;
  late String? _ses = widget.alarm?.ses;
  String? _hata;

  @override
  void initState() {
    super.initState();
    final a = widget.alarm;
    final now = ref.read(clockProvider)();
    _dk = a == null ? ((now.hour + 1) % 24) * 60 : (a.zaman != null ? a.zaman!.hour * 60 + a.zaman!.minute : a.dk);
  }

  @override
  void dispose() {
    _metin.dispose();
    super.dispose();
  }

  /// Gün seçilmediyse: tek seferlik alarmın kendi günü; o an geçtiyse ya da alarm yeniyse sıradaki
  /// [_dk] anı (bugün geçtiyse yarın).
  DateTime? get _birKez {
    if (_gunler != 0) return null;
    final now = ref.read(clockProvider)();
    if (widget.alarm?.zaman case final z?) {
      final ayniGun = DateTime(z.year, z.month, z.day, _dk ~/ 60, _dk % 60);
      if (ayniGun.isAfter(now)) return ayniGun;
    }
    final t = DateTime(now.year, now.month, now.day, _dk ~/ 60, _dk % 60);
    return t.isAfter(now) ? t : DateTime(now.year, now.month, now.day + 1, _dk ~/ 60, _dk % 60);
  }

  Future<void> _kaydet() async {
    final depo = ref.read(alarmDeposuProvider);
    final kur = ref.read(alarmlariKurProvider);
    final a = widget.alarm;
    // Seçildikten sonra listeden silinmiş dosya.
    final s = _ses;
    if (s != null && s.startsWith(dosyaOnEki) && !(await depo.sesler()).any((d) => '$dosyaOnEki${d.yol}' == s)) _ses = sesYok;
    try {
      if (a == null) {
        await depo.ekle(zaman: _birKez, gunler: _gunler, dk: _dk, metin: _metin.text, ses: _ses, tur: _tur);
      } else {
        await depo.saatYaz(a.id, zaman: _birKez, gunler: _gunler, dk: _dk);
        await depo.guncelle(a.id, metin: _metin.text, ses: () => _ses, durum: AlarmDurumu.acik);
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _hata = '${e.message}');
      return;
    }
    await kur();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _sesSec() async {
    final s = await alarmSesiSec(context, simdiki: _etkinSes);
    if (s != null && mounted) setState(() => _ses = s);
  }

  String get _etkinSes => alarmSesi(
        Alarm(id: widget.alarm?.id ?? '', ses: _ses, tur: _tur),
        ref.read(alarmlarProvider).value ?? const [],
        ref.read(alarmAyarlariProvider).value ?? const AlarmAyarlari(),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dosyalar = ref.watch(alarmSesleriProvider).value ?? const <AlarmSesDosyasi>[];
    final a = widget.alarm;
    final birKez = _birKez;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(a == null ? 'Yeni alarm' : a.tur.ad, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        if (a == null)
          SegmentedButton<AlarmTuru>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: AlarmTuru.uyanma, label: Text('Uyanma')),
              ButtonSegment(value: AlarmTuru.ders, label: Text('Ders')),
              ButtonSegment(value: AlarmTuru.diger, label: Text('Diğer')),
            ],
            selected: {_tur},
            onSelectionChanged: (s) => setState(() => _tur = s.first),
          ),
        Center(
          child: TextButton(
            key: const Key('alarm-saat'),
            onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _dk ~/ 60, minute: _dk % 60));
              if (t != null) setState(() => _dk = t.hour * 60 + t.minute);
            },
            child: Text(saatMetni(_dk), style: theme.textTheme.displayMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
        ),
        Wrap(spacing: 4, children: [
          for (var g = 1; g <= 7; g++)
            FilterChip(showCheckmark: false, labelPadding: EdgeInsets.zero, label: Text(gunKisaAdlari[g - 1]), selected: _gunler & (1 << (g - 1)) != 0, onSelected: (_) => setState(() => _gunler ^= 1 << (g - 1))),
        ]),
        const SizedBox(height: 4),
        Text(birKez == null ? '${gunlerMetni(_gunler)} ${saatMetni(_dk)}' : 'Bir kez: ${birKez.day}.${birKez.month} ${gunAdlari[birKez.weekday - 1]} ${saatMetni(_dk)}', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(controller: _metin, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Ne için? (isteğe bağlı)')),
        ListTile(
          key: const Key('alarm-ses'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(_etkinSes == sesYok ? Icons.volume_off_rounded : Icons.music_note_rounded),
          title: const Text('Ses'),
          subtitle: Text(sesAdi(_etkinSes, dosyalar)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _sesSec,
        ),
        if (_tur == AlarmTuru.uyanma && _etkinSes == sesYok) SessizUyari(sesEkle: _sesSec),
        if (_hata != null) Text(_hata!, style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 8),
        Row(children: [
          if (a != null && a.id != uyanmaAlarmId)
            TextButton(
              onPressed: () async {
                final kur = ref.read(alarmlariKurProvider);
                await ref.read(alarmDeposuProvider).sil([a.id]);
                await kur();
                if (context.mounted) Navigator.pop(context);
              },
              child: Text('Sil', style: TextStyle(color: theme.colorScheme.error)),
            ),
          TextButton.icon(key: const Key('alarm-dene'), onPressed: () => alarmDene(ref, _tur, _etkinSes), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Dene')),
          const Spacer(),
          FilledButton(key: const Key('alarm-kaydet'), onPressed: _kaydet, child: const Text('Kur')),
        ]),
      ]),
    );
  }
}
