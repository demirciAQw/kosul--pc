import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../domain/yapilacak.dart';
import '../yapilacak_providers.dart';

/// Ödev ya da görev ekler / düzenler: başlangıç ve bitiş tarihi, her gün yapılacak iş, hatırlatma.
Future<void> yapilacakDuzenle(BuildContext context, WidgetRef ref, {Yapilacak? yapilacak}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: altBosluk(c)),
        child: _Form(yapilacak: yapilacak),
      ),
    );

class _Form extends ConsumerStatefulWidget {
  const _Form({this.yapilacak});
  final Yapilacak? yapilacak;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _baslik = TextEditingController(text: widget.yapilacak?.baslik ?? '');
  late final _ders = TextEditingController(text: widget.yapilacak?.ders ?? '');
  late var _tur = widget.yapilacak?.tur ?? YapilacakTuru.odev;
  late DateTime? _bas = widget.yapilacak?.baslangic;
  late DateTime? _son = widget.yapilacak?.sonTarih;
  late var _herGun = widget.yapilacak?.herGun ?? false;
  late var _hatirlat = widget.yapilacak?.otomatikHatirlat ?? true;
  String? _hata;

  @override
  void dispose() {
    _baslik.dispose();
    _ders.dispose();
    super.dispose();
  }

  Future<void> _tarih(bool bas) async {
    final now = ref.read(clockProvider)();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDate: (bas ? _bas : _son) ?? (bas ? now : _bas ?? now),
      helpText: bas ? 'Başlangıç tarihi' : 'Bitiş tarihi',
    );
    if (d != null) setState(() => bas ? _bas = d : _son = d);
  }

  Future<void> _kaydet() async {
    final b = _baslik.text.trim();
    if (b.isEmpty) return setState(() => _hata = 'Ne yapılacağını yaz.');
    if (_bas != null && _son != null && _son!.isBefore(_bas!)) return setState(() => _hata = 'Bitiş tarihi başlangıçtan önce olamaz.');
    final depo = ref.read(yapilacakDeposuProvider);
    final ders = _ders.text.trim().isEmpty ? null : _ders.text.trim();
    final y = widget.yapilacak;
    if (y == null) {
      await depo.ekle(baslik: b, tur: _tur, ders: ders, baslangic: _bas, sonTarih: _son, herGun: _herGun, otomatikHatirlat: _hatirlat);
    } else {
      await depo.guncelle(y.id, baslik: b, tur: _tur, ders: () => ders, baslangic: () => _bas, sonTarih: () => _son, herGun: _herGun, otomatikHatirlat: _hatirlat);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _gun(String ad, DateTime? d, bool bas) => Expanded(
        child: OutlinedButton(
          key: Key(bas ? 'yapilacak-bas' : 'yapilacak-son'),
          onPressed: () => _tarih(bas),
          onLongPress: d == null ? null : () => setState(() => bas ? _bas = null : _son = null),
          child: Text(d == null ? ad : '$ad: ${d.day}.${d.month}.${d.year}', textAlign: TextAlign.center),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final y = widget.yapilacak;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(y == null ? 'Yeni ödev ya da görev' : 'Düzenle', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        SegmentedButton<YapilacakTuru>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: YapilacakTuru.odev, label: Text('Ödev')),
            ButtonSegment(value: YapilacakTuru.gorev, label: Text('Görev')),
          ],
          selected: {_tur == YapilacakTuru.eksikBilgi ? YapilacakTuru.gorev : _tur},
          onSelectionChanged: (s) => setState(() => _tur = s.first),
        ),
        TextField(
          key: const Key('yapilacak-baslik'),
          controller: _baslik,
          autofocus: y == null,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Ne yapılacak?', errorText: _hata),
        ),
        TextField(controller: _ders, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ders (isteğe bağlı)')),
        const SizedBox(height: 12),
        Row(children: [_gun('Başlangıç', _bas, true), const SizedBox(width: 8), _gun('Bitiş', _son, false)]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Bitişe kadar her gün'),
          subtitle: const Text('Kutusu her gün yeniden boşalır'),
          value: _herGun,
          onChanged: (v) => setState(() => _herGun = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hatırlat'),
          subtitle: Text(_herGun ? 'Her gün, o gün yapmadıysan' : 'Başlangıç günü, haftada bir, bitişe 7, 3, 1 gün kala ve son gün'),
          value: _hatirlat,
          onChanged: (v) => setState(() => _hatirlat = v),
        ),
        const SizedBox(height: 8),
        Row(children: [
          if (y != null) ...[
            if (y.herGun && y.acik)
              TextButton(
                onPressed: () async {
                  await ref.read(yapilacakDeposuProvider).guncelle(y.id, durum: YapilacakDurumu.bitti);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Tamamen bitti'),
              ),
            TextButton(
              onPressed: () async {
                await ref.read(yapilacakDeposuProvider).guncelle(y.id, durum: YapilacakDurumu.iptal);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text('Kaldır', style: TextStyle(color: theme.colorScheme.error)),
            ),
          ],
          const Spacer(),
          FilledButton(key: const Key('yapilacak-kaydet'), onPressed: _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}
