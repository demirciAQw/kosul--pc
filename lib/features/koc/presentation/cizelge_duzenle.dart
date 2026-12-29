import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/core_providers.dart';
import '../../../core/utils/alt_bosluk.dart';
import '../../../core/utils/sayfayi_kapat.dart';
import '../../takvim/domain/takvim.dart';
import '../data/koc_form_kaydi.dart';
import '../domain/gun_cizelgesi.dart';
import '../domain/koc_cizelge.dart';
import '../koc_providers.dart';

/// Günlük çizelgeye kayıt ekler ya da var olanı düzeltir. [ders]: programdaki dersin satırı (yeni kayıt o
/// saate yazılır); [okul] ya da [blok]: düzeltilen kayıt.
Future<void> cizelgeDuzenle(BuildContext context, {required DateTime gun, CizelgeSatiri? ders, OkulKaydi? okul, CizelgeKaydi? blok}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + altBosluk(c)),
        child: CizelgeFormu(gun: gun, ders: ders, okul: okul, blok: blok),
      ),
    );

/// Okul ve DYK `okulda_islenen`e (konu durumu oradan hesaplanır), öbürleri saatli blok olarak yazılır.
class _Secenek {
  const _Secenek(this.ad, this.tur, {this.okul = false, this.dyk = false});
  final String ad;
  final CizelgeTuru tur;
  final bool okul;
  final bool dyk;
}

const _okulSecenekleri = [_Secenek('Okul', CizelgeTuru.ders, okul: true), _Secenek('DYK', CizelgeTuru.ders, okul: true, dyk: true)];
const _blokSecenekleri = [
  _Secenek('Çalışma', CizelgeTuru.calisma),
  _Secenek('Etüt', CizelgeTuru.etut),
  _Secenek('Dinlenme', CizelgeTuru.serbest),
  _Secenek('Yemek', CizelgeTuru.yemek),
  _Secenek('Yol', CizelgeTuru.yol),
  _Secenek('Diğer', CizelgeTuru.diger),
];

class CizelgeFormu extends ConsumerStatefulWidget {
  const CizelgeFormu({super.key, required this.gun, this.ders, this.okul, this.blok});
  final DateTime gun;
  final CizelgeSatiri? ders;
  final OkulKaydi? okul;
  final CizelgeKaydi? blok;

  @override
  ConsumerState<CizelgeFormu> createState() => _CizelgeFormuState();
}

class _CizelgeFormuState extends ConsumerState<CizelgeFormu> {
  late final List<_Secenek> _secenekler;
  late _Secenek _sec;
  late final TextEditingController _ders;
  late final TextEditingController _ne;

  /// Kaydın günü: gece yarısından önce başlayan blokta bir önceki gün.
  late final DateTime _gun;
  int? _bas;
  int? _bit;
  bool _bos = false, _mesgul = false;

  /// Yeni okul kaydında saat yalnız öğrenci seçtiyse yazılır: uydurma saat kaydı kendi dersinden ayırır.
  bool _saatSecildi = false;
  String? _hata;

  bool get _saatsiz => _yeni && widget.ders == null && _sec.okul && !_saatSecildi;
  bool get _dersli => _sec.okul || const {CizelgeTuru.calisma, CizelgeTuru.etut, CizelgeTuru.ders}.contains(_sec.tur);
  bool get _yeni => widget.okul == null && widget.blok == null;

  static int _dk(DateTime t) => t.hour * 60 + t.minute;

  @override
  void initState() {
    super.initState();
    final o = widget.okul, b = widget.blok, d = widget.ders;
    final g = b?.baslangic ?? widget.gun;
    _gun = DateTime(g.year, g.month, g.day);
    if (o != null) {
      _secenekler = _okulSecenekleri;
      _sec = _okulSecenekleri[o.dyk ? 1 : 0];
      _bas = o.basDk;
      _bit = o.bitDk;
    } else if (b != null) {
      // Koçun yazdığı, listede olmayan tür (uyku, telefon) düzeltirken kaybolmaz.
      final eldeki = _blokSecenekleri.where((s) => s.tur == b.tur).firstOrNull;
      _sec = eldeki ?? _Secenek(b.tur.ad, b.tur);
      _secenekler = [if (eldeki == null) _sec, ..._blokSecenekleri];
      _bas = _dk(b.baslangic);
      _bit = b.bitis == null ? null : _dk(b.bitis!);
    } else if (d != null) {
      _secenekler = _okulSecenekleri;
      _sec = _okulSecenekleri[d.dyk ? 1 : 0];
      // "Okul" diye tek kalemin saati dersin saati değildir.
      if (d.ders.isNotEmpty) {
        _bas = _dk(d.bas!);
        _bit = _dk(d.bit!);
      }
    } else {
      _secenekler = [_blokSecenekleri.first, ..._okulSecenekleri, ..._blokSecenekleri.skip(1)];
      _sec = _secenekler.first;
      final now = ref.read(clockProvider)();
      final bugun = now.year == _gun.year && now.month == _gun.month && now.day == _gun.day;
      final son = bugun ? _dk(now) ~/ 5 * 5 : 18 * 60;
      _bas = son < 60 ? 0 : son - 60;
      _bit = son < 5 ? 5 : son;
    }
    _ders = TextEditingController(text: o?.ders ?? b?.ders ?? d?.ders ?? '');
    _ne = TextEditingController(text: o?.konu ?? b?.aciklama ?? '');
  }

  @override
  void dispose() {
    _ders.dispose();
    _ne.dispose();
    super.dispose();
  }

  Future<void> _saat(bool bas) async {
    final dk = (bas ? _bas : _bit) ?? _bas ?? 9 * 60;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: dk ~/ 60, minute: dk % 60));
    if (t == null || !mounted) return;
    setState(() {
      final yeni = t.hour * 60 + t.minute;
      if (_saatsiz) {
        // Okul kaydında ilk seçim: öteki saat ders süresi kadar uzağa konur.
        _bas = bas ? yeni : math.max<int>(0, yeni - 40);
        _bit = bas ? math.min<int>(1439, yeni + 40) : yeni;
      } else if (bas) {
        // Süre korunur.
        if (_bas != null && _bit != null) _bit = (_bit! + yeni - _bas! + 1440) % 1440;
        _bas = yeni;
      } else {
        _bit = yeni;
      }
      _saatSecildi = true;
    });
  }

  String? _denetle() {
    final ders = _ders.text.trim(), ne = _ne.text.trim();
    if (_sec.okul) {
      if (ders.isEmpty) return 'Hangi ders olduğunu yaz.';
      if (ne.isEmpty && !_bos) return 'Ne işlediğinizi yaz.';
      if (!_saatsiz && (_bas == null) != (_bit == null)) return 'Başlangıç ve bitişi birlikte seç.';
      if (!_saatsiz && _bas != null && _bit! <= _bas!) return 'Bitiş başlangıçtan sonra olmalı.';
    } else {
      if (ders.isEmpty && ne.isEmpty && const {CizelgeTuru.calisma, CizelgeTuru.etut, CizelgeTuru.diger}.contains(_sec.tur)) return 'Ne yaptığını yaz.';
      if (_bas == _bit) return 'Başlangıç ve bitiş aynı olamaz.';
    }
    if (_saatsiz || _bas == null) return null;
    final now = ref.read(clockProvider)();
    if (_an(_bas!).isAfter(now)) return 'Daha gelmemiş bir saat. Plan yapmak için Bugün\'den çalışma ekle.';
    if (!_sec.okul && _bit != null) {
      final sure = (_bit! - _bas! + 1440) % 1440;
      if (sure > 12 * 60) return 'Bitiş başlangıçtan önce görünüyor. Saatleri kontrol et.';
      if (_an(_bas! + sure).isAfter(now.add(const Duration(minutes: 5)))) return 'Bitiş saati daha gelmedi.';
    }
    return null;
  }

  DateTime _an(int dk) => DateTime(_gun.year, _gun.month, _gun.day, dk ~/ 60, dk % 60);

  Future<void> _kaydet() async {
    final hata = _denetle();
    if (hata != null) return setState(() => _hata = hata);
    if (_mesgul) return;
    setState(() => _mesgul = true);
    final depo = ref.read(kocCizelgeDeposuProvider);
    // Alanı görünmeyen türde ders saklanmaz; öğrenci onu düzeltemezdi.
    final ders = _dersli ? _ders.text.trim() : '', ne = _ne.text.trim();
    final bas0 = _saatsiz ? null : _bas, bit0 = _saatsiz ? null : _bit;
    final o = widget.okul, b = widget.blok;
    try {
      if (_bos) {
        await ref.read(kocFormKaydiProvider).dersler(_gun, [DersCevabi(ders: ders, dyk: _sec.dyk, konu: ne, bosGecti: true, basDk: bas0)]);
      } else if (o != null) {
        await depo.okulYerineYaz(o.id, ders: ders, konu: ne, dyk: _sec.dyk, basDk: bas0, bitDk: bit0);
      } else if (_sec.okul) {
        await depo.okulEkle(tarih: _gun, ders: ders, konu: ne, kaynak: 'ben', dyk: _sec.dyk, basDk: bas0, bitDk: bit0);
      } else {
        final bas = _an(_bas!);
        final bit = _bit == null ? null : _an(_bit! < _bas! ? _bit! + 1440 : _bit!);
        final d = ders.isEmpty ? null : ders;
        b != null
            ? await depo.cizelgeYerineYaz(b.id, baslangic: bas, bitis: bit, tur: _sec.tur, aciklama: ne, ders: d)
            : await depo.cizelgeEkle(baslangic: bas, bitis: bit, tur: _sec.tur, aciklama: ne, ders: d, kaynak: CizelgeKaynagi.elle, yinelemeyiAtla: false);
      }
      if (mounted) sayfayiKapat(context);
    } on Exception catch (_) {
      if (mounted) {
        setState(() {
          _mesgul = false;
          _hata = 'Kaydedilemedi.';
        });
      }
    }
  }

  Future<void> _sil() async {
    final depo = ref.read(kocCizelgeDeposuProvider);
    widget.okul != null ? await depo.okulSil(widget.okul!.id) : await depo.cizelgeSil(widget.blok!.id);
    if (mounted) sayfayiKapat(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final programda = widget.ders != null;
    String saat(int? dk) => dk == null ? '?' : saatMetni(dk);
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          programda ? '${widget.ders!.baslik} · ${saat(_dk(widget.ders!.bas!))}–${saat(_dk(widget.ders!.bit!))}' : '${_yeni ? 'Ne yaptın?' : 'Düzelt'} · ${gunKisaAdlari[_gun.weekday - 1]} ${_gun.day}.${_gun.month}',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (!programda) ...[
          Wrap(spacing: 8, children: [
            for (final s in _secenekler) ChoiceChip(key: Key('cizelge-tur-${s.ad}'), label: Text(s.ad), selected: identical(s, _sec), onSelected: (_) => setState(() => _sec = s)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton(key: const Key('cizelge-bas'), onPressed: () => _saat(true), child: Text('Başlangıç ${saat(_saatsiz ? null : _bas)}')),
            OutlinedButton(key: const Key('cizelge-bit'), onPressed: () => _saat(false), child: Text('Bitiş ${saat(_saatsiz ? null : _bit)}')),
            if (_sec.okul && !_saatsiz && _bas != null)
              TextButton(
                key: const Key('cizelge-saatsiz'),
                onPressed: () => setState(() {
                  if (_yeni) {
                    _saatSecildi = false;
                  } else {
                    _bas = _bit = null;
                  }
                }),
                child: const Text('Saati bilmiyorum'),
              ),
          ]),
          const SizedBox(height: 8),
        ],
        if (_dersli && (widget.ders?.ders ?? '').isEmpty) ...[
          TextField(
            key: const Key('cizelge-ders'),
            controller: _ders,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: _sec.okul ? 'Ders' : 'Ders (isteğe bağlı)'),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          key: const Key('cizelge-ne'),
          controller: _ne,
          autofocus: programda,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: _bos ? 'Boş derste ne yaptın? (isteğe bağlı)' : _sec.okul ? 'Ne işlediniz?' : 'Ne yaptın?'),
        ),
        if (programda && (widget.ders?.ders ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilterChip(key: const Key('cizelge-bos'), label: const Text('Ders boş geçti'), selected: _bos, onSelected: (v) => setState(() => _bos = v)),
          ),
        if (_hata != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_hata!, style: TextStyle(color: theme.colorScheme.error))),
        const SizedBox(height: 12),
        Row(children: [
          if (!_yeni) TextButton(key: const Key('cizelge-sil'), onPressed: _sil, child: Text('Sil', style: TextStyle(color: theme.colorScheme.error))),
          const Spacer(),
          FilledButton(key: const Key('cizelge-kaydet'), onPressed: _mesgul ? null : _kaydet, child: const Text('Kaydet')),
        ]),
      ]),
    );
  }
}
