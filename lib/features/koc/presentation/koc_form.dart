import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../../saglik/domain/saglik.dart' show enAzUykuDk, enCokUykuDk, sureMetni;
import '../../takvim/domain/calisma_saatleri.dart';
import '../../takvim/takvim_providers.dart';
import '../../yapilacaklar/presentation/yapilacak_duzenle.dart';
import '../data/koc_bildirim_deposu.dart' show kocCevapIsle;
import '../data/koc_form_kaydi.dart';
import '../domain/koc_gunluk_sorular.dart' show kursOkullaBirlikte;
import '../domain/koc_istek.dart' show anaKanal;
import '../domain/koc_sorular.dart';
import '../domain/koc_tablo.dart';
import '../koc_providers.dart';

/// Koçun günlük sorusunun formu, alttan açılır. Kaydedilen cevap telefonda kalır; Claude'a istek gitmez.
Future<void> kocFormuAc(BuildContext context, KocSoru soru) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + altBosluk(c)),
        child: KocFormu(soru: soru, kapat: () => sayfayiKapat(c)),
      ),
    );

/// Sorunun ait olduğu gün (anahtarındaki tarih; yoksa bugün).
DateTime soruGunu(KocSoru s, DateTime simdi) {
  final m = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(s.anahtar);
  final d = m == null ? null : DateTime.tryParse(m[0]!);
  return d ?? DateTime(simdi.year, simdi.month, simdi.day);
}

class _DersSatiri {
  _DersSatiri({String ders = '', this.saatler = '', this.dyk = false, this.sabit = false}) : ders = TextEditingController(text: ders);
  final TextEditingController ders;
  final konu = TextEditingController();
  final String saatler;
  final bool dyk;

  /// Programdan gelen ders: adı değişmez.
  final bool sabit;
  bool bos = false;

  void dispose() {
    ders.dispose();
    konu.dispose();
  }
}

class KocFormu extends ConsumerStatefulWidget {
  const KocFormu({super.key, required this.soru, required this.kapat});
  final KocSoru soru;
  final VoidCallback kapat;

  @override
  ConsumerState<KocFormu> createState() => _KocFormuState();
}

class _KocFormuState extends ConsumerState<KocFormu> {
  final _yazi = TextEditingController();
  var _dersler = <_DersSatiri>[];
  int? _dk;
  PlanDurumu? _durum;
  CalismaSaati? _saat;
  KocTablo? _tablo;
  final _alanlar = <String, String>{};
  bool _hazir = false, _mesgul = false, _kapaniyor = false;
  String? _hata;

  KocFormKaydi get _kayit => ref.read(kocFormKaydiProvider);
  DateTime get _gun => soruGunu(widget.soru, ref.read(clockProvider)());

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  @override
  void dispose() {
    _yazi.dispose();
    for (final d in _dersler) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _yukle() async {
    final s = widget.soru;
    switch (s.olay) {
      case SoruOlayi.uyku:
        _dk = await _kayit.uykuOnerisi();
      case SoruOlayi.okul || SoruOlayi.kurs:
        final takvim = await ref.read(takvimDeposuProvider).hepsi();
        final birlikte = kursOkullaBirlikte(takvim, _gun);
        _dersler = [
          for (final d in gununDersleri(takvim, _gun))
            if (s.olay == SoruOlayi.kurs ? d.kurs : (!d.kurs || birlikte)) _DersSatiri(ders: d.ders, saatler: d.saatler, dyk: d.kurs, sabit: true),
        ];
        if (_dersler.isEmpty) _dersler = [for (var i = 0; i < 3; i++) _DersSatiri(dyk: s.olay == SoruOlayi.kurs)];
      case SoruOlayi.calisma:
        final gun = _gun;
        final saatler = calismaSaatleri(await ref.read(takvimDeposuProvider).hepsi(), await ref.read(oturumPlaniDeposuProvider).hepsi(bas: gunAnahtariYaz(gun)), gun);
        _saat = saatler.where((c) => 'calisma:${c.anahtar}' == s.anahtar).firstOrNull;
      case SoruOlayi.tablo:
        final g = await ref.read(kocGorevDeposuProvider).bul(s.anahtar.split(':').elementAtOrNull(1) ?? '');
        _tablo = g?.tabloId == null ? null : await ref.read(kocTabloDeposuProvider).bul(g!.tabloId!);
      default:
        break;
    }
    if (mounted) setState(() => _hazir = true);
  }

  bool get _dolu => switch (widget.soru.olay) {
        SoruOlayi.uyku => _dk != null,
        SoruOlayi.okul || SoruOlayi.kurs => _dersler.any((d) => d.ders.text.trim().isNotEmpty && (d.bos || d.konu.text.trim().isNotEmpty)),
        SoruOlayi.calisma => _durum != null,
        SoruOlayi.tablo => _alanlar.values.any((v) => v.trim().isNotEmpty),
        _ => _yazi.text.trim().isNotEmpty,
      };

  Future<void> _kaydet() async {
    final gun = _gun;
    setState(() {
      _mesgul = true;
      _hata = null;
    });
    try {
      switch (widget.soru.olay) {
        case SoruOlayi.uyku:
          await _kayit.uyku(gun, _dk!);
        case SoruOlayi.okul || SoruOlayi.kurs:
          if (_dersler.any((d) => d.ders.text.trim().isEmpty && d.konu.text.trim().isNotEmpty)) throw ArgumentError('Konusunu yazdığın dersin adını da yaz.');
          await _kayit.dersler(gun, [
            for (final d in _dersler)
              if (d.ders.text.trim().isNotEmpty) DersCevabi(ders: d.ders.text.trim(), dyk: d.dyk, konu: d.konu.text, bosGecti: d.bos),
          ]);
        case SoruOlayi.calisma:
          await _kayit.calisma(widget.soru.anahtar, _durum!, _yazi.text, saat: _saat);
        case SoruOlayi.tablo:
          final t = _tablo;
          if (t != null) await _kayit.tablo(t, gun, {for (final e in _alanlar.entries) if (e.value.trim().isNotEmpty) e.key: e.value});
        default:
          await _kayit.bosZaman(gun, _yazi.text.trim(), dk: _dk);
      }
      await _bitir();
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _hata = '${e.message}');
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  /// Soru kapanır, sıradaki hazırsa hemen gelir.
  Future<void> _bitir() async {
    if (_kapaniyor) return;
    _kapaniyor = true;
    final servis = ref.read(kocSoruServisiProvider);
    final bildirimler = ref.read(kocBildirimDeposuProvider);
    final simdi = ref.read(clockProvider)();
    if (widget.soru.id.isNotEmpty) await servis.cevapla(widget.soru.id);
    await kocCevapIsle(bildirimler, simdi);
    widget.kapat();
    await servis.guncelle();
  }

  Future<void> _kocaAnlat() async {
    if (_kapaniyor) return;
    _kapaniyor = true;
    final router = GoRouter.of(context);
    ref.read(kocAktifKanalProvider.notifier).sec(anaKanal);
    await ref.read(kocSoruServisiProvider).sohbeteTasi(widget.soru);
    widget.kapat();
    router.go(AppRoutes.koc);
  }

  Widget _secenekler<T>(List<(T, String)> l, T? secili, void Function(T?) sec) => Wrap(spacing: 8, children: [
        for (final (v, ad) in l) ChoiceChip(label: Text(ad), selected: secili == v, onSelected: (s) => setState(() => sec(s ? v : null))),
      ]);

  Widget _metin(TextEditingController c, String ipucu, {Key? key}) => TextField(
        key: key,
        controller: c,
        minLines: 1,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(hintText: ipucu, isDense: true, border: const OutlineInputBorder()),
      );

  Widget _govde(ThemeData theme) {
    switch (widget.soru.olay) {
      case SoruOlayi.uyku:
        void degis(int f) => setState(() => _dk = (_dk! + f).clamp(enAzUykuDk, enCokUykuDk));
        return Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filledTonal(key: const Key('uyku-az'), tooltip: '15 dakika az', onPressed: () => degis(-15), icon: const Icon(Icons.remove_rounded)),
            SizedBox(width: 150, child: Text(sureMetni(_dk!), key: const Key('uyku-sure'), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall)),
            IconButton.filledTonal(key: const Key('uyku-cok'), tooltip: '15 dakika çok', onPressed: () => degis(15), icon: const Icon(Icons.add_rounded)),
          ]),
          const SizedBox(height: 8),
          Text('Uyku verimin de kaydolsun istersen saatinin uyku ekranının görüntüsünü koça at.',
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]);
      case SoruOlayi.okul || SoruOlayi.kurs:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, d) in _dersler.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: d.sabit
                        ? Text('${d.dyk ? 'DYK · ' : ''}${d.ders.text}${d.saatler.isEmpty ? '' : '  ${d.saatler}'}', style: theme.textTheme.labelLarge)
                        : _metin(d.ders, 'Ders', key: Key('form-ders-$i')),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(key: Key('form-bos-$i'), label: const Text('Boş geçti'), selected: d.bos, onSelected: (v) => setState(() => d.bos = v)),
                ]),
                const SizedBox(height: 4),
                _metin(d.konu, d.bos ? 'Boş derste ne yaptın?' : 'Ne işlediniz?', key: Key('form-konu-$i')),
              ]),
            ),
          Wrap(spacing: 8, children: [
            TextButton.icon(
              onPressed: () => setState(() => _dersler.add(_DersSatiri(dyk: widget.soru.olay == SoruOlayi.kurs))),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Ders ekle'),
            ),
            TextButton.icon(key: const Key('form-odev'), onPressed: () => yapilacakDuzenle(context, ref), icon: const Icon(Icons.assignment_outlined, size: 18), label: const Text('Ödev ekle')),
            TextButton(key: const Key('form-yoktu'), onPressed: _mesgul ? null : _bitir, child: Text(widget.soru.olay == SoruOlayi.kurs ? 'DYK yoktu' : 'Okul yoktu')),
          ]),
        ]);
      case SoruOlayi.calisma:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _secenekler(const [(PlanDurumu.tamam, 'Bitirdim'), (PlanDurumu.yarim, 'Yarım kaldı'), (PlanDurumu.yapilmadi, 'Yapamadım')], _durum, (v) => _durum = v),
          const SizedBox(height: 8),
          _metin(_yazi, 'Ne yaptın, ne kaldı?', key: const Key('form-metin')),
        ]);
      case SoruOlayi.tablo:
        final t = _tablo;
        if (t == null) return const Text('Bu tablo artık yok.');
        return TabloAlanlari(tablo: t, degerler: _alanlar, degisti: () => setState(() {}));
      default:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _metin(_yazi, 'Neye harcadın?', key: const Key('form-metin')),
          const SizedBox(height: 8),
          _secenekler(const [(30, '30 dk'), (60, '1 sa'), (120, '2 sa'), (180, '3 sa'), (240, '4 sa')], _dk, (v) => _dk = v),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_hazir) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    return SingleChildScrollView(
      key: const Key('koc-form'),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.soru.metin, style: theme.textTheme.titleMedium),
        const SizedBox(height: 14),
        _govde(theme),
        if (_hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: TextStyle(color: theme.colorScheme.error))),
        const SizedBox(height: 14),
        Row(children: [
          TextButton(key: const Key('form-anlat'), onPressed: _mesgul ? null : _kocaAnlat, child: const Text('Koça anlat')),
          const Spacer(),
          FilledButton(key: const Key('form-kaydet'), onPressed: _mesgul || !_dolu ? null : _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}

/// Bir tablonun sütunları için giriş alanları (form ve satır düzenleme). [degerler] yerinde değişir.
class TabloAlanlari extends StatelessWidget {
  const TabloAlanlari({super.key, required this.tablo, required this.degerler, required this.degisti});
  final KocTablo tablo;
  final Map<String, String> degerler;
  final VoidCallback degisti;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final s in tablo.sutunlar)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: s.tur == SutunTuru.secim || s.tur == SutunTuru.evet
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.baslik, style: Theme.of(context).textTheme.labelLarge),
                    Wrap(spacing: 8, children: [
                      for (final o in s.tur == SutunTuru.evet ? const ['evet', 'hayır'] : s.secenekler)
                        ChoiceChip(
                          label: Text(o),
                          selected: degerler[s.ad] == o,
                          onSelected: (v) {
                            v ? degerler[s.ad] = o : degerler.remove(s.ad);
                            degisti();
                          },
                        ),
                    ]),
                  ])
                : TextFormField(
                    key: Key('alan-${s.ad}'),
                    initialValue: degerler[s.ad],
                    minLines: 1,
                    maxLines: s.tur == SutunTuru.metin ? 4 : 1,
                    keyboardType: switch (s.tur) {
                      SutunTuru.sayi => const TextInputType.numberWithOptions(decimal: true),
                      SutunTuru.metin => TextInputType.multiline,
                      _ => TextInputType.datetime,
                    },
                    inputFormatters: [if (s.tur == SutunTuru.saat) FilteringTextInputFormatter.allow(RegExp(r'[0-9:.]'))],
                    decoration: InputDecoration(
                      labelText: s.baslik,
                      hintText: switch (s.tur) { SutunTuru.sure => 'örn. 1:30', SutunTuru.saat => 'örn. 22:45', _ => null },
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) {
                      v.trim().isEmpty ? degerler.remove(s.ad) : degerler[s.ad] = v;
                      degisti();
                    },
                  ),
          ),
      ]);
}
