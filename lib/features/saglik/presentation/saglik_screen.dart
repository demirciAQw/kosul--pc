import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/health_tables.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../domain/saglik.dart';
import '../saglik_providers.dart';

/// Son iki ayın uyku, stres ve hareket kayıtları. Güne dokununca uyku ve stres elle düzeltilir;
/// düzeltilen değer koçun okuduğunun ve telefonun kaydının önüne geçer.
class SaglikScreen extends ConsumerWidget {
  const SaglikScreen({super.key});

  Future<void> _hepsiniSil(BuildContext context, WidgetRef ref) async {
    final onay = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kayıtların hepsi silinsin mi?'),
        content: const Text('Uyku, stres ve hareket kayıtları bu telefondan silinir. Health Connect\'teki verin, koça daha önce giden '
            'mesajlar ve eski yedeklerin değişmez. Paylaşım açık kalırsa son iki hafta Health Connect\'ten yeniden alınır.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
        ],
      ),
    );
    if (onay == true) await ref.read(saglikDeposuProvider).hepsiniSil();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kayitlar = ref.watch(saglikGunleriProvider).value;
    final gunler = saglikSec(kayitlar ?? const []);
    return Scaffold(
      appBar: AppBar(title: const Text('Uyku, stres ve hareket'), actions: [
        if (gunler.isNotEmpty) IconButton(tooltip: 'Hepsini sil', icon: const Icon(Icons.delete_outline), onPressed: () => _hepsiniSil(context, ref)),
      ]),
      body: kayitlar == null
          ? const Center(child: CircularProgressIndicator())
          : gunler.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Henüz kayıt yok. Koça saatinin uyku ekranının görüntüsünü atabilirsin.', key: Key('saglik-bos'), textAlign: TextAlign.center),
                  ),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  for (final g in gunler) _GunKarti(g),
                ]),
    );
  }
}

class _GunKarti extends StatelessWidget {
  const _GunKarti(this.gun);
  final SaglikSecim gun;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget satir(IconData simge, String metin, String? kaynak) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(simge, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(TextSpan(text: metin, children: [
                if (kaynak != null) TextSpan(text: '  $kaynak', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ])),
            ),
          ]),
        );
    final u = gun.uyku, s = gun.stres, h = gun.hareket;
    return Card(
      key: Key('saglik-gun-${gun.gun}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => SaglikDuzeltSayfasi(gun)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(saglikGunAdi(gun.gun), style: theme.textTheme.titleSmall)),
              Icon(Icons.edit_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
            ]),
            if (u != null) satir(Icons.bedtime_outlined, uykuMetni(u, gun.verim), u.kaynak == healthSourceSaid ? 'sen söyledin' : saglikKaynakAdi(u.kaynak)),
            if (s != null) satir(Icons.insights_outlined, 'Stres ${stresMetni(s)}', saglikKaynakAdi(s.kaynak)),
            if (h != null && hareketMetni(h).isNotEmpty) satir(Icons.directions_walk_rounded, hareketMetni(h), null),
          ]),
        ),
      ),
    );
  }
}

/// Bir günün uykusunu ve stres ortalamasını elle düzeltme.
class SaglikDuzeltSayfasi extends ConsumerStatefulWidget {
  const SaglikDuzeltSayfasi(this.gun, {super.key});
  final SaglikSecim gun;

  @override
  ConsumerState<SaglikDuzeltSayfasi> createState() => _SaglikDuzeltSayfasiState();
}

class _SaglikDuzeltSayfasiState extends ConsumerState<SaglikDuzeltSayfasi> {
  late final _saat = TextEditingController(text: widget.gun.uyku == null ? '' : '${widget.gun.uyku!.uykuDk! ~/ 60}');
  late final _dakika = TextEditingController(text: widget.gun.uyku == null ? '' : '${widget.gun.uyku!.uykuDk! % 60}');
  late final _stres = TextEditingController(text: widget.gun.stres?.stresOrt == null ? '' : '${widget.gun.stres!.stresOrt!.round()}');
  String? _hata;

  @override
  void dispose() {
    _saat.dispose();
    _dakika.dispose();
    _stres.dispose();
    super.dispose();
  }

  /// Yalnız değiştirilen değer elle yazılmış sayılır; boşaltılan değer o gün için kaldırılır.
  Future<void> _kaydet() async {
    int? sayi(TextEditingController c) => int.tryParse(c.text.trim());
    final uykuBos = _saat.text.trim().isEmpty && _dakika.text.trim().isEmpty;
    final dk = (sayi(_saat) ?? 0) * 60 + (sayi(_dakika) ?? 0);
    final stresBos = _stres.text.trim().isEmpty;
    final stres = sayi(_stres);
    if (!uykuBos && (dk < enAzUykuDk || dk > enCokUykuDk || (sayi(_dakika) ?? 0) > 59)) {
      setState(() => _hata = 'Uyku süresini saat ve dakika olarak yaz.');
      return;
    }
    if (!stresBos && (stres == null || stres < 1 || stres > 100)) {
      setState(() => _hata = 'Stres 1 ile 100 arasında olmalı.');
      return;
    }
    final yeniUyku = uykuBos ? 0 : dk, yeniStres = stresBos ? 0 : stres!;
    final eskiMaks = widget.gun.stres?.stresMaks;
    final uykuDegisti = yeniUyku != (widget.gun.uyku?.uykuDk ?? 0);
    final stresDegisti = yeniStres != (widget.gun.stres?.stresOrt?.round() ?? 0);
    if (uykuDegisti || stresDegisti) {
      await ref.read(saglikDeposuProvider).duzelt(
            widget.gun.gun,
            uykuDk: uykuDegisti ? yeniUyku : null,
            stresOrt: stresDegisti ? yeniStres.toDouble() : null,
            stresMaks: yeniStres > 0 && eskiMaks != null && eskiMaks >= yeniStres ? eskiMaks : null,
          );
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silinir = [widget.gun.uyku?.kaynak, widget.gun.stres?.kaynak].any((k) => k == healthSourceManual || k == healthSourceScreenshot || k == healthSourceSaid);
    Widget alan(String anahtar, TextEditingController c, String ad) => Expanded(
          child: TextField(key: Key(anahtar), controller: c, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ad)),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + altBosluk(context)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${saglikGunAdi(widget.gun.gun)} sabahı biten gece', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Row(children: [
          alan('saglik-saat', _saat, 'Uyku (saat)'),
          const SizedBox(width: 12),
          alan('saglik-dakika', _dakika, 'Dakika'),
          const SizedBox(width: 12),
          alan('saglik-stres', _stres, 'Stres ort.'),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Yanlış olanı düzelt ya da boşalt. Boşalttığın değer koça gitmez.', style: theme.textTheme.bodySmall),
        ),
        if (_hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: TextStyle(color: theme.colorScheme.error))),
        const SizedBox(height: 16),
        Row(children: [
          if (silinir)
            TextButton(
              key: const Key('saglik-gun-sil'),
              onPressed: () async {
                await ref.read(saglikDeposuProvider).gunuSil(widget.gun.gun);
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Kaydı sil'),
            ),
          const Spacer(),
          FilledButton(key: const Key('saglik-kaydet'), onPressed: _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}
