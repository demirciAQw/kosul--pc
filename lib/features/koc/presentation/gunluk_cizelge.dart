import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/palette.dart';
import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../takvim/domain/takvim.dart';
import '../../takvim/presentation/calisma_duzenle.dart';
import '../domain/gun_cizelgesi.dart';
import '../domain/koc_cizelge.dart';
import '../domain/koc_gunluk.dart';
import '../domain/koc_tablo.dart' show tabloBos;
import '../koc_providers.dart';
import 'cizelge_duzenle.dart';

/// Çizelgeyi besleyen kayıtlardan biri değişince yeni değer.
final _surumProvider = StreamProvider.autoDispose<int>((ref) async* {
  final db = ref.watch(appDatabaseProvider);
  var n = 0;
  yield n;
  await for (final _ in db.tableUpdates(TableUpdateQuery.onAllTables([
    db.kocCizelge, db.okuldaIslenen, db.oturumPlanlari, db.studySessions, db.sessionItems, db.takvimKalemleri, db.kocGunluk, db.kocTabloSatirlari, //
  ]))) {
    yield ++n;
  }
});

final _gunProvider = FutureProvider.autoDispose.family<List<CizelgeSatiri>, DateTime>((ref, gun) {
  ref.watch(_surumProvider);
  return ref.watch(kocCizelgeDeposuProvider).gun(gun);
});

/// Günlük çizelge: seçilen gün saat sırasıyla (okul, DYK, etüt, oturum, uygulama dışında çalışma), altında
/// saati bilinmeyenler ve koçun notları. Satıra dokununca kendi kaydı düzelir.
class GunlukCizelge extends ConsumerStatefulWidget {
  const GunlukCizelge({super.key});

  @override
  ConsumerState<GunlukCizelge> createState() => _GunlukCizelgeState();
}

class _GunlukCizelgeState extends ConsumerState<GunlukCizelge> with AutomaticKeepAliveClientMixin {
  late DateTime _gun;

  /// Konular sekmesine geçip dönünce seçilen gün kalır.
  @override
  bool get wantKeepAlive => true;

  DateTime get _bugun {
    final s = ref.read(clockProvider)();
    return DateTime(s.year, s.month, s.day);
  }

  @override
  void initState() {
    super.initState();
    _gun = _bugun;
  }

  void _kaydir(int gun) {
    final g = DateTime(_gun.year, _gun.month, _gun.day + gun);
    setState(() => _gun = g.isAfter(_bugun) ? _bugun : g);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final bugun = _bugun;
    final pzt = DateTime(_gun.year, _gun.month, _gun.day - (_gun.weekday - 1));
    final satirlar = ref.watch(_gunProvider(_gun)).value;
    final saatli = [for (final s in satirlar ?? const <CizelgeSatiri>[]) if (s.bas != null) s];
    final saatsiz = [for (final s in satirlar ?? const <CizelgeSatiri>[]) if (s.bas == null) s];
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('cizelge-ekle'),
        onPressed: () => cizelgeDuzenle(context, gun: _gun),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ekle'),
      ),
      body: Column(children: [
        Row(children: [
          IconButton(tooltip: 'Önceki hafta', onPressed: () => _kaydir(-7), icon: const Icon(Icons.chevron_left_rounded)),
          for (var i = 0; i < 7; i++) Expanded(child: _gunDugmesi(theme, DateTime(pzt.year, pzt.month, pzt.day + i), bugun)),
          IconButton(
            tooltip: 'Sonraki hafta',
            onPressed: DateTime(pzt.year, pzt.month, pzt.day + 7).isAfter(bugun) ? null : () => _kaydir(7),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ]),
        const Divider(height: 1),
        Expanded(
          child: satirlar == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 96 + altBosluk(context)), children: [
                  Text('${gunAdlari[_gun.weekday - 1]} ${_gun.day}.${_gun.month}', style: theme.textTheme.titleMedium),
                  if (satirlar.isEmpty) const Padding(padding: EdgeInsets.only(top: 12), child: Text('Bu gün için kayıt yok. Ekle\'ye dokun ya da koça anlat.')),
                  for (final s in saatli) _Satir(satir: s, gun: _gun),
                  if (saatsiz.isNotEmpty) ...[
                    Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text('Saati yazılmayanlar ve notlar', style: theme.textTheme.titleSmall)),
                    for (final s in saatsiz) _Satir(satir: s, gun: _gun),
                  ],
                ]),
        ),
      ]),
    );
  }

  Widget _gunDugmesi(ThemeData theme, DateTime g, DateTime bugun) {
    final secili = g == _gun, gelecek = g.isAfter(bugun);
    final renk = secili ? theme.colorScheme.onPrimaryContainer : (gelecek ? theme.disabledColor : theme.colorScheme.onSurface);
    return Semantics(
      selected: secili,
      button: true,
      child: InkWell(
        key: Key('cizelge-gun-${g.day}'),
        borderRadius: BorderRadius.circular(12),
        onTap: gelecek ? null : () => setState(() => _gun = g),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: secili ? theme.colorScheme.primaryContainer : null, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text(gunKisaAdlari[g.weekday - 1], maxLines: 1, style: theme.textTheme.labelSmall?.copyWith(color: renk)),
            Text('${g.day}', style: theme.textTheme.titleSmall?.copyWith(color: renk)),
          ]),
        ),
      ),
    );
  }
}

class _Satir extends ConsumerWidget {
  const _Satir({required this.satir, required this.gun});
  final CizelgeSatiri satir;
  final DateTime gun;

  Color _renk() => switch (satir.tur) {
        CizelgeTuru.ders => KocumColors.blue,
        CizelgeTuru.calisma || CizelgeTuru.etut => KocumColors.green,
        CizelgeTuru.telefon => KocumColors.red,
        _ => KocumColors.amber,
      };

  /// Satırın kendisine dokununca: yazılmamış derse yazılır, tek kayıtlı satırda o kayıt açılır.
  VoidCallback? _ac(BuildContext context, WidgetRef ref) {
    final s = satir;
    if (s.calisma != null) return () => calismaDuzenle(context, calisma: s.calisma);
    if (s.oturumId != null) return () => context.push(AppRoutes.sessionResults(s.oturumId!));
    if (s.programda) return () => cizelgeDuzenle(context, gun: gun, ders: s);
    return _girdiAc(context, ref, s.girdiler.first);
  }

  VoidCallback? _girdiAc(BuildContext context, WidgetRef ref, CizelgeGirdisi g) {
    if (g.okul != null) return () => cizelgeDuzenle(context, gun: gun, okul: g.okul);
    if (g.blok != null) return () => cizelgeDuzenle(context, gun: gun, blok: g.blok);
    if (g.not != null) return () => _notDuzelt(context, ref, g.not!);
    if (g.bos != null) return () => context.push(AppRoutes.kocTablo(tabloBos));
    return _ac(context, ref);
  }

  Future<void> _notDuzelt(BuildContext context, WidgetRef ref, GunlukNotu n) async {
    final c = TextEditingController(text: n.metin);
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(satir.baslik),
        content: TextField(controller: c, maxLength: gunlukEnUzun, minLines: 1, maxLines: 5),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'sil'), child: Text('Sil', style: TextStyle(color: Theme.of(d).colorScheme.error))),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(d, 'kaydet'), child: const Text('Kaydet')),
        ],
      ),
    );
    final metin = c.text;
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    final depo = ref.read(kocGunlukDeposuProvider);
    if (r == 'sil') await depo.sil(n.id);
    if (r == 'kaydet' && metin.trim().isNotEmpty) await depo.duzelt(n.id, metin);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = satir;
    final soluk = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    String saat(DateTime t) => saatMetni(t.hour * 60 + t.minute);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (s.bas != null)
            SizedBox(
              width: 88,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${s.bas!.isBefore(gun) ? 'dün ' : ''}${saat(s.bas!)}–${s.bit == null ? '?' : saat(s.bit!)}', style: theme.textTheme.labelMedium),
              ),
            ),
          Container(width: 4, decoration: BoxDecoration(color: KocumColors.adaptive(_renk(), theme.brightness), borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                onTap: _ac(context, ref),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.baslik, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (s.bekliyor) Text(s.tur == CizelgeTuru.ders ? 'Ne işlediğinizi yaz' : 'Ne yaptığını yaz', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
                  ]),
                ),
              ),
              for (final g in s.girdiler)
                InkWell(
                  onTap: _girdiAc(context, ref, g),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text.rich(TextSpan(children: [
                      if (g.metin.isNotEmpty) TextSpan(text: '${g.metin}  '),
                      TextSpan(text: g.kaynak, style: soluk),
                    ])),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
