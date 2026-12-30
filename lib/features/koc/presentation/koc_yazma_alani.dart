import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../data/koc_kanal_deposu.dart';
import '../domain/coach_model.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_istek.dart';
import '../../ses/dikte.dart';
import '../../ses/presentation/dikte_dugmesi.dart';
import '../../ses/presentation/sesli_sohbet_screen.dart';
import '../../ses/ses_motoru.dart';
import '../koc_providers.dart';
import 'koc_ek_secici.dart';

/// Yazma alanı: ekler, metin, "+" , model seçimi ve gönder/durdur. Taslak sohbet başına saklanır.
class KocYazmaAlani extends ConsumerStatefulWidget {
  const KocYazmaAlani({super.key, required this.gonderildi});

  /// Mesaj yola çıktı (liste en alta iner).
  final VoidCallback gonderildi;

  @override
  ConsumerState<KocYazmaAlani> createState() => KocYazmaAlaniState();
}

class KocYazmaAlaniState extends ConsumerState<KocYazmaAlani> {
  final _field = TextEditingController();
  final _odak = FocusNode();

  /// Gönderilmeyi bekleyen ekler (medya köküne göre göreli yollar, `koc/…`).
  var _ekler = <String>[];
  bool _yukleniyor = false;
  late String _kanal = ref.read(kocAktifKanalProvider);

  @override
  void initState() {
    super.initState();
    _taslakAc();
    _field.addListener(_taslakYaz);
    // Ekran bu istekle ilk kez açılmış olabilir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _disaridan(ref.read(kocYazilacakProvider));
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _odak.dispose();
    super.dispose();
  }

  void _taslakAc() {
    final t = ref.read(kocTaslaklarProvider)[_kanal] ?? const KocTaslak();
    _ekler = [...t.ekler];
    _field.text = t.metin;
  }

  void _taslakYaz() {
    if (ref.read(kocDuzenlenenProvider) != null) return;
    final t = KocTaslak(metin: _field.text, ekler: [..._ekler]);
    final h = ref.read(kocTaslaklarProvider);
    t.bos ? h.remove(_kanal) : h[_kanal] = t;
  }

  /// "Koçun dosyaları"ndan gelen metin ve ekler; göndermez.
  void _disaridan(KocTaslak? t) {
    if (t == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(kocYazilacakProvider.notifier).sec(null);
      setState(() => _ekler = [for (final e in _ekler) if (!t.ekler.contains(e)) e, ...t.ekler].take(kocEnCokEk).toList());
      if (t.metin.isNotEmpty) yaz([_field.text.trim(), t.metin].where((s) => s.isNotEmpty).join('\n'));
      _taslakYaz();
    });
  }

  /// Öneri çipi: metni yazar, göndermez.
  void yaz(String metin) {
    _field.value = TextEditingValue(text: metin, selection: TextSelection.collapsed(offset: metin.length));
    _odak.requestFocus();
  }

  Future<void> _gonder() async {
    final t = _field.text.trim();
    if (t.isEmpty && _ekler.isEmpty) return;
    if (ref.read(kocSohbetDenetleyiciProvider).gonderiyor) return;
    // Süren dikte gönderilmiş yazıyı geri getirmesin.
    unawaited(ref.read(dikteProvider.notifier).birak());
    final ekler = [..._ekler];
    final duzenlenen = ref.read(kocDuzenlenenProvider);
    ref.read(kocDuzenlenenProvider.notifier).sec(null);
    // Düzenleme bitince, ondan önce yazılmakta olan taslak geri gelir.
    if (duzenlenen == null) ref.read(kocTaslaklarProvider).remove(_kanal);
    _field.removeListener(_taslakYaz);
    setState(_taslakAc);
    _field.addListener(_taslakYaz);
    widget.gonderildi();
    await ref.read(kocSohbetDenetleyiciProvider.notifier).gonder(t, ekler: ekler, duzenlenen: duzenlenen?.id);
  }

  Future<void> _ekSec() async {
    final kaynak = await kocEkKaynagiSec(context);
    if (kaynak == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final kanal = _kanal;
    setState(() => _yukleniyor = true);
    try {
      final yeni = await kocEkAl(ref, kaynak, enCok: kocEnCokEk - _ekler.length, uyari: (m) => messenger.showSnackBar(SnackBar(content: Text(m))));
      if (!mounted || yeni.isEmpty) return;
      if (kanal == _kanal) {
        setState(() => _ekler.addAll(yeni));
        _taslakYaz();
      } else {
        // Dosya seçilirken sohbet değişti: ekler seçildikleri sohbetin taslağına gider.
        final h = ref.read(kocTaslaklarProvider);
        final t = h[kanal] ?? const KocTaslak();
        h[kanal] = KocTaslak(metin: t.metin, ekler: [...t.ekler, ...yeni]);
      }
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Dosya eklenemedi.')));
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  Future<void> _ekCikar(String yol) async {
    final duzenlenenin = ref.read(kocDuzenlenenProvider)?.ekler.contains(yol) ?? false;
    setState(() => _ekler.remove(yol));
    _taslakYaz();
    if (duzenlenenin || (ref.read(kocDosyalarProvider).value?[yol]?.rafta ?? false)) return; // eski mesajın ya da rafın dosyası
    // Henüz hiçbir mesaja bağlı değil: silmek güvenli.
    try {
      await ref.read(mediaStorageProvider).delete(yol);
    } catch (_) {}
  }

  Future<void> _modelSec() async {
    await showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => const _ModelSayfasi());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(kocAktifKanalProvider, (_, yeni) => setState(() {
          _kanal = yeni;
          _field.removeListener(_taslakYaz);
          _taslakAc();
          _field.addListener(_taslakYaz);
        }));
    ref.listen<KocTaslak?>(kocYazilacakProvider, (_, t) => _disaridan(t));
    ref.listen<KocMesaj?>(kocDuzenlenenProvider, (_, m) {
      if (m != null) {
        setState(() => _ekler = [...m.ekler]);
        yaz(m.metin);
      }
    });
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final durum = ref.watch(kocSohbetDenetleyiciProvider.select((d) => (gonderiyor: d.gonderiyor, kanal: d.kanal, durduruluyor: d.durduruluyor)));
    final ayar = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
    final duzenlenen = ref.watch(kocDuzenlenenProvider);
    final burada = durum.gonderiyor && durum.kanal == _kanal;
    final genel = _kanal == yeniGenelKanal || (ref.watch(kocKanallarProvider).value ?? const <KocKanal>[]).any((k) => k.id == _kanal && k.genel);
    final ses = ref.watch(sesAktifProvider);
    const cizgisiz = InputBorder.none;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Material(
          color: cs.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (duzenlenen != null)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Row(children: [
                    Icon(Icons.edit_outlined, size: 18, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Mesajını düzenliyorsun', style: theme.textTheme.labelLarge)),
                    IconButton(
                      key: const Key('koc-duzenleme-iptal'),
                      tooltip: 'Vazgeç',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        ref.read(kocDuzenlenenProvider.notifier).sec(null);
                        setState(_taslakAc);
                      },
                    ),
                  ]),
                ),
              if (_ekler.isNotEmpty)
                SizedBox(
                  height: 76,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), children: [
                    for (final e in _ekler)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Stack(alignment: Alignment.center, children: [
                          Padding(padding: const EdgeInsets.only(top: 6, right: 8), child: KocEkResmi(yol: e, boyut: 64)),
                          Positioned(
                            right: 0,
                            top: 0,
                            child: InkWell(
                              key: Key('koc-ek-cikar-$e'),
                              onTap: () => _ekCikar(e),
                              child: CircleAvatar(radius: 12, backgroundColor: cs.inverseSurface, foregroundColor: cs.onInverseSurface, child: const Icon(Icons.close, size: 15)),
                            ),
                          ),
                        ]),
                      ),
                  ]),
                ),
              TextField(
                key: const Key('koc-input'),
                controller: _field,
                focusNode: _odak,
                minLines: 1,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: genel ? 'Ne sormak istersin?' : 'Koça yaz',
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  border: cizgisiz,
                  enabledBorder: cizgisiz,
                  focusedBorder: cizgisiz,
                ),
              ),
              Row(children: [
                IconButton(
                  key: const Key('koc-ek'),
                  tooltip: 'Fotoğraf ya da dosya ekle',
                  onPressed: _yukleniyor || _ekler.length >= kocEnCokEk ? null : _ekSec,
                  icon: _yukleniyor ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_rounded, size: 26),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                    key: const Key('koc-model'),
                    onPressed: _modelSec,
                    style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant, padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 40)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text('${ayar.duzen == KocDuzeni.guclu ? ayar.model.ad : ayar.duzen.ad}${ayar.hizli ? ' · Hızlı' : ''}', overflow: TextOverflow.ellipsis)),
                      const Icon(Icons.expand_more_rounded, size: 18),
                    ]),
                    ),
                  ),
                ),
                if (!burada) DikteDugmesi(key: const Key('koc-dikte'), alan: _field),
                if (burada)
                  IconButton.filled(
                    key: const Key('koc-durdur'),
                    tooltip: 'Durdur',
                    onPressed: durum.durduruluyor ? null : ref.read(kocSohbetDenetleyiciProvider.notifier).durdur,
                    icon: const Icon(Icons.stop_rounded),
                  )
                else
                  ListenableBuilder(
                    listenable: _field,
                    builder: (_, _) {
                      final bos = _field.text.trim().isEmpty && _ekler.isEmpty;
                      // Yazacak bir şey yokken aynı yer sesli sohbeti açar.
                      if (bos && ses && !durum.gonderiyor && duzenlenen == null) {
                        return IconButton.filled(
                          key: const Key('koc-sesli'),
                          tooltip: 'Sesli sohbet',
                          onPressed: _yukleniyor ? null : () => sesliSohbetAc(context, ref),
                          icon: const Icon(Icons.graphic_eq_rounded),
                        );
                      }
                      return IconButton.filled(
                        key: const Key('koc-gonder'),
                        tooltip: durum.gonderiyor ? 'Öbür sohbette cevap yazılıyor' : 'Gönder',
                        onPressed: durum.gonderiyor || _yukleniyor ? null : _gonder,
                        style: bos ? IconButton.styleFrom(backgroundColor: cs.surfaceContainerHighest, foregroundColor: cs.onSurfaceVariant) : null,
                        icon: const Icon(Icons.arrow_upward_rounded),
                      );
                    },
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ModelSayfasi extends ConsumerWidget {
  const _ModelSayfasi();

  static const _aciklama = {
    KocModelSecimi.sonnet: 'Günlük kullanım için dengeli',
    KocModelSecimi.opus: 'Zor sorular için; daha pahalı',
    KocModelSecimi.fable: 'En güçlüsü ve en pahalısı; hesapta 30 gün veri saklama ister',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(kocAyarlarProvider).value ?? const KocAyarlari();
    final cs = Theme.of(context).colorScheme;
    void yaz(KocAyarlari y) => ref.read(kocAyarlarProvider.notifier).guncelle(y);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final d in const [KocDuzeni.dengeli, KocDuzeni.ucuz])
            ListTile(
              key: Key('koc-duzen-${d.anahtar}'),
              title: Text(d.ad),
              subtitle: Text(d == KocDuzeni.ucuz ? 'Hep küçük model; zor soruda ve planda daha çok hata yapabilir' : 'Günlük mesajlar küçük modelde, soru ve plan ${a.model.ad} modelinde'),
              trailing: a.duzen == d ? Icon(Icons.check_rounded, color: cs.primary) : null,
              onTap: () {
                yaz(a.copyWith(duzen: d));
                Navigator.pop(context);
              },
            ),
          const Divider(),
          for (final m in KocModelSecimi.values)
            ListTile(
              key: Key('koc-model-${m.anahtar}'),
              title: Text('Hep ${m.ad}'),
              subtitle: Text(_aciklama[m]!),
              trailing: a.duzen == KocDuzeni.guclu && a.model == m ? Icon(Icons.check_rounded, color: cs.primary) : null,
              onTap: () {
                yaz(a.copyWith(model: m, duzen: KocDuzeni.guclu));
                Navigator.pop(context);
              },
            ),
          const Divider(),
          SwitchListTile(
            key: const Key('koc-model-hizli'),
            title: const Text('Hızlı cevap'),
            subtitle: const Text('Cevaplamadan önce daha az düşünür'),
            value: a.hizli,
            onChanged: (v) => yaz(a.copyWith(hizli: v)),
          ),
        ]),
      ),
    );
  }
}
