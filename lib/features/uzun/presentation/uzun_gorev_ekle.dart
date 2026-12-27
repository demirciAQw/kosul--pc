import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../uzun_providers.dart';

/// Yeni uzun vadeli görev: ne, son günü, adımları (her satır bir adım).
Future<void> uzunGorevEkle(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(padding: EdgeInsets.only(bottom: altBosluk(c)), child: const _Form()),
    );

class _Form extends ConsumerStatefulWidget {
  const _Form();

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  final _baslik = TextEditingController();
  final _ders = TextEditingController();
  final _adimlar = TextEditingController();
  DateTime? _son;
  String? _hata;

  @override
  void dispose() {
    _baslik.dispose();
    _ders.dispose();
    _adimlar.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    if (_baslik.text.trim().isEmpty) return setState(() => _hata = 'Ne yapmak istediğini yaz.');
    try {
      await ref.read(uzunGorevDeposuProvider).ekle(
            baslik: _baslik.text,
            ders: _ders.text.trim().isEmpty ? null : _ders.text.trim(),
            sonTarih: _son,
            adimlar: _adimlar.text.split('\n'),
          );
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _hata = '${e.message}');
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Yeni uzun vadeli görev', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(
          key: const Key('uzun-baslik'),
          controller: _baslik,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Ne yapmak istiyorsun?', errorText: _hata),
        ),
        TextField(controller: _ders, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ders (isteğe bağlı)')),
        TextField(
          key: const Key('uzun-adimlar'),
          controller: _adimlar,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Adımlar (isteğe bağlı)', helperText: 'Her satıra bir adım', alignLabelWithHint: true),
        ),
        const SizedBox(height: 12),
        Row(children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(_son == null ? 'Son gün' : '${_son!.day}.${_son!.month}.${_son!.year}'),
            onPressed: () async {
              final d = await uzunSonGunSec(context, ref, _son);
              if (d != null) setState(() => _son = d);
            },
          ),
          const Spacer(),
          FilledButton(key: const Key('uzun-kaydet'), onPressed: _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}

Future<DateTime?> uzunSonGunSec(BuildContext context, WidgetRef ref, DateTime? simdiki) {
  final now = ref.read(clockProvider)();
  return showDatePicker(
    context: context,
    firstDate: DateTime(now.year - 1),
    lastDate: DateTime(now.year + 3, 12, 31),
    initialDate: simdiki ?? now.add(const Duration(days: 30)),
    helpText: 'Son gün',
  );
}
