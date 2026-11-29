import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';

final _okumaProvider = FutureProvider.autoDispose<List<Map<String, Object?>>>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final rows = await db.customSelect('SELECT zaman, kanal, komut, turler, adet FROM koc_okuma_gunlugu ORDER BY zaman DESC, id DESC LIMIT 200').get();
  return [for (final r in rows) Map<String, Object?>.from(r.data)];
});

/// Koça/araçlara hangi veri türü ne kadar verildi (son 200). İçerik değil, yalnız tür ve sayı.
class OkumaGunluguScreen extends ConsumerWidget {
  const OkumaGunluguScreen({super.key});

  String _iki(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(_okumaProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Okuma günlüğü'), actions: [IconButton(tooltip: 'Yenile', icon: const Icon(Icons.refresh), onPressed: () => ref.invalidate(_okumaProvider))]),
      body: l.isEmpty
          ? const Center(child: Text('Henüz kayıt yok.'))
          : ListView(children: [
              for (final r in l)
                ListTile(
                  dense: true,
                  title: Text('${r['komut']} · ${r['kanal']}'),
                  subtitle: Text(_adet(r['adet'] as String)),
                  trailing: Text(_zaman(r['zaman'] as int)),
                ),
            ]),
    );
  }

  String _zaman(int s) {
    final d = DateTime.fromMillisecondsSinceEpoch(s * 1000);
    return '${_iki(d.day)}.${_iki(d.month)} ${_iki(d.hour)}:${_iki(d.minute)}';
  }

  String _adet(String json) {
    try {
      final m = jsonDecode(json) as Map;
      return m.isEmpty ? '-' : m.entries.map((e) => '${e.key}: ${e.value}').join(', ');
    } catch (_) {
      return '-';
    }
  }
}
