import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/palette.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../domain/calisma_saatleri.dart';
import '../domain/takvim.dart';
import '../takvim_providers.dart';

/// Bugün kartında bir çalışma saati: saati, ne yapılacağı ve bittiyse sonucu.
class CalismaSatiri extends StatelessWidget {
  const CalismaSatiri({super.key, required this.calisma, required this.simdi});
  final CalismaSaati calisma;
  final DateTime simdi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = calisma;
    final gecti = !c.bit.isAfter(simdi), suruyor = !gecti && !c.bas.isAfter(simdi);
    final alt = [
      c.ne.isEmpty ? 'Ne çalışacağını yaz' : c.ne,
      if (c.durum != PlanDurumu.planli) c.durum.ad,
    ].join(' · ');
    return InkWell(
      key: ValueKey('calisma-${c.anahtar}'),
      onTap: () => calismaDuzenle(context, calisma: c),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 92, child: Text(c.saatler, style: theme.textTheme.labelMedium)),
          Container(width: 4, height: 34, decoration: BoxDecoration(color: KocumColors.green, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.baslik,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: suruyor ? FontWeight.w700 : null, color: gecti ? theme.colorScheme.onSurfaceVariant : null),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(alt, style: theme.textTheme.bodySmall?.copyWith(color: c.ne.isEmpty ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          Icon(
            switch (c.durum) {
              PlanDurumu.tamam => Icons.check_circle_rounded,
              PlanDurumu.yarim => Icons.timelapse_rounded,
              PlanDurumu.yapilmadi => Icons.cancel_outlined,
              PlanDurumu.planli => Icons.edit_outlined,
            },
            size: 18,
            color: c.durum == PlanDurumu.tamam ? KocumColors.blue : theme.colorScheme.onSurfaceVariant,
          ),
        ]),
      ),
    );
  }
}

/// Çalışma saatinde ne yapılacağını ve bittiyse ne olduğunu yazar. [calisma] yoksa tek seferlik yeni
/// çalışma ekler.
Future<void> calismaDuzenle(BuildContext context, {CalismaSaati? calisma}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(padding: EdgeInsets.only(bottom: altBosluk(c)), child: _Form(calisma: calisma)),
    );

class _Form extends ConsumerStatefulWidget {
  const _Form({this.calisma});
  final CalismaSaati? calisma;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _ne = TextEditingController(text: widget.calisma?.ne ?? '');
  late final _sonuc = TextEditingController(text: widget.calisma?.plan?.sonuc ?? '');
  late var _durum = widget.calisma?.durum ?? PlanDurumu.planli;
  late DateTime _gun;
  late int _bas;
  late int _bit;
  String? _hata;

  @override
  void initState() {
    super.initState();
    final now = ref.read(clockProvider)();
    final c = widget.calisma;
    // 23'ten sonra önerilen saat 00:00'dır: o yarının saatidir.
    _gun = c?.bas ?? (now.hour == 23 ? DateTime(now.year, now.month, now.day + 1) : now);
    _bas = c != null ? c.bas.hour * 60 + c.bas.minute : ((now.hour + 1) % 24) * 60;
    _bit = c != null ? c.bit.hour * 60 + c.bit.minute : (_bas + 60) % 1440;
  }

  @override
  void dispose() {
    _ne.dispose();
    _sonuc.dispose();
    super.dispose();
  }

  Future<void> _saat(bool bas) async {
    final dk = bas ? _bas : _bit;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: dk ~/ 60, minute: dk % 60));
    if (t == null) return;
    setState(() {
      final yeni = t.hour * 60 + t.minute;
      if (bas) {
        _bit = (_bit + yeni - _bas + 1440) % 1440;
        _bas = yeni;
      } else {
        _bit = yeni;
      }
    });
  }

  Future<void> _kaydet() async {
    final c = widget.calisma;
    if (_bas == _bit) return setState(() => _hata = 'Başlangıç ve bitiş aynı olamaz.');
    await ref.read(oturumPlaniDeposuProvider).yaz(
          id: c?.takvimId == null ? c?.plan?.id : null,
          gun: gunAnahtariYaz(_gun),
          takvimId: c?.takvimId,
          baslangicDk: _bas,
          bitisDk: _bit,
          ne: _ne.text,
          durum: _durum,
          sonuc: _sonuc.text.trim() == (c?.plan?.sonuc ?? '') ? null : _sonuc.text,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.calisma;
    final etut = c?.takvimId != null;
    final gecti = c != null && !c.bit.isAfter(ref.watch(clockProvider)());
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c == null ? 'Çalışma ekle' : '${c.baslik} · ${gunKisaAdlari[c.bas.weekday - 1]} ${c.saatler}', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(
          key: const Key('calisma-ne'),
          controller: _ne,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Ne çalışacaksın?', hintText: '345 Türev testi 3 ve 4', errorText: _hata),
        ),
        const SizedBox(height: 12),
        if (!etut)
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
              onPressed: () async {
                final now = ref.read(clockProvider)();
                final d = await showDatePicker(context: context, firstDate: now.subtract(const Duration(days: 7)), lastDate: now.add(const Duration(days: 180)), initialDate: _gun);
                if (d != null) setState(() => _gun = d);
              },
              child: Text('${_gun.day}.${_gun.month} ${gunKisaAdlari[_gun.weekday - 1]}'),
            ),
            OutlinedButton(onPressed: () => _saat(true), child: Text('Başlangıç ${saatMetni(_bas)}')),
            OutlinedButton(onPressed: () => _saat(false), child: Text('Bitiş ${saatMetni(_bit)}')),
          ]),
        if (gecti || _durum != PlanDurumu.planli) ...[
          Text('Nasıl geçti?', style: theme.textTheme.labelLarge),
          Wrap(spacing: 8, children: [
            for (final d in const [PlanDurumu.tamam, PlanDurumu.yarim, PlanDurumu.yapilmadi])
              ChoiceChip(label: Text(d.ad), selected: _durum == d, onSelected: (on) => setState(() => _durum = on ? d : PlanDurumu.planli)),
          ]),
          TextField(
            key: const Key('calisma-sonuc'),
            controller: _sonuc,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Ne oldu? (isteğe bağlı)'),
          ),
        ],
        const SizedBox(height: 8),
        Row(children: [
          if (c?.plan != null && !etut)
            TextButton(
              onPressed: () async {
                await ref.read(oturumPlaniDeposuProvider).sil(c!.plan!.id);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text('Sil', style: TextStyle(color: theme.colorScheme.error)),
            ),
          const Spacer(),
          FilledButton(key: const Key('calisma-kaydet'), onPressed: _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}
