import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../koc/domain/koc_istek.dart' show kocIslemKaynagi;
import '../koc/koc_providers.dart';
import 'dikte.dart';
import 'domain/okunacak_metin.dart';
import 'ses_motoru.dart';

enum SesliAdim { kapali, dinliyor, dusunuyor, konusuyor, durakladi }

class SesliDurum {
  const SesliDurum({this.adim = SesliAdim.kapali, this.duyulan = '', this.okunan = '', this.seviye = 0, this.hata, this.sesYok = false});
  final SesliAdim adim;

  /// Öğrencinin o an söylediği.
  final String duyulan;

  /// Koçun o an okunan cümlesi.
  final String okunan;
  final double seviye;
  final String? hata;

  /// Telefonda Türkçe okuma sesi yok: cevap yalnız yazı olarak görünür.
  final bool sesYok;

  SesliDurum copyWith({SesliAdim? adim, String? duyulan, String? okunan, double? seviye, String? Function()? hata, bool? sesYok}) => SesliDurum(
        adim: adim ?? this.adim,
        duyulan: duyulan ?? this.duyulan,
        okunan: okunan ?? this.okunan,
        seviye: seviye ?? this.seviye,
        hata: hata != null ? hata() : this.hata,
        sesYok: sesYok ?? this.sesYok,
      );
}

/// Eller serbest konuşma: dinler, açık sohbete yazar, cevabı cümle cümle okur, yeniden dinler. Sohbetin
/// kendisi aynıdır (aynı koç, aynı kurallar, aynı harcama sınırı); konuşulan her şey yazı olarak kalır.
/// Uygulama arkaya gidince mikrofon kapanır.
class SesliSohbet extends Notifier<SesliDurum> {
  StreamSubscription<SesOlayi>? _abone;
  ProviderSubscription<KocSohbetDurumu>? _koc;

  /// Süren turun sırası: kesilen turun geç gelen cevabı okunmaz.
  int _tur = 0;
  int _verilen = 0, _okunan = 0;
  bool _cevapBitti = true;
  int _bos = 0;
  final _cumleler = <String, String>{};

  /// Cevabın en son görülen cümleleri.
  var _liste = const <String>[];

  @override
  SesliDurum build() {
    ref.onDispose(() {
      _abone?.cancel();
      _koc?.close();
    });
    return const SesliDurum();
  }

  SesMotoru get _motor => ref.read(sesMotoruProvider);

  Future<void> ac() async {
    if (state.adim != SesliAdim.kapali) return;
    await ref.read(dikteProvider.notifier).birak();
    _bos = 0;
    _abone = _motor.olaylar.listen(_olay);
    _koc = ref.listen(kocSohbetDenetleyiciProvider, (_, d) => _akti(d));
    unawaited(_motor.ekranAcik(true));
    await _dinle();
  }

  Future<void> kapat() async {
    if (!ref.mounted || state.adim == SesliAdim.kapali) return;
    _tur++;
    unawaited(_abone?.cancel());
    _abone = null;
    _koc?.close();
    _koc = null;
    state = const SesliDurum();
    await _motor.sus();
    await _motor.birak();
    await _motor.ekranAcik(false);
  }

  /// Ortadaki düğme: konuşurken keser ve dinler, dinlerken sözü bitirir, düşünürken vazgeçirir.
  Future<void> dokun() async {
    switch (state.adim) {
      case SesliAdim.kapali:
        break;
      case SesliAdim.dinliyor:
        await _motor.bitir();
      case SesliAdim.dusunuyor || SesliAdim.konusuyor:
        _tur++;
        ref.read(kocSohbetDenetleyiciProvider.notifier).durdur();
        await _motor.sus();
        await _dinle();
      case SesliAdim.durakladi:
        _bos = 0;
        await _dinle();
    }
  }

  /// Mikrofonu kapatır; ekran açık kalır.
  Future<void> durakla([String? hata]) async {
    if (state.adim == SesliAdim.kapali) return;
    _tur++;
    state = state.copyWith(adim: SesliAdim.durakladi, seviye: 0, hata: () => hata);
    await _motor.sus();
    await _motor.birak();
  }

  Future<void> _dinle() async {
    if (state.adim == SesliAdim.kapali && _abone == null) return;
    state = state.copyWith(adim: SesliAdim.dinliyor, duyulan: '', seviye: 0, hata: () => null);
    await _motor.dinle();
  }

  void _olay(SesOlayi o) {
    switch (o) {
      case SesOkundu():
        _parcaBitti(o);
      case _ when state.adim != SesliAdim.dinliyor:
        break;
      case SesKismi(:final metin):
        if (metin.isNotEmpty) state = state.copyWith(duyulan: metin);
      case SesSon(:final metin):
        _bos = 0;
        unawaited(_gonder(metin));
      case SesHata(:final hata):
        if (hata == SesHatasi.bos) {
          ++_bos < 2 ? unawaited(_dinle()) : unawaited(durakla());
        } else {
          unawaited(durakla(hata.metin));
        }
      case SesSeviyesi(:final oran):
        state = state.copyWith(seviye: oran);
      case SesHazir():
        break;
    }
  }

  Future<void> _gonder(String metin) async {
    final tur = ++_tur;
    _verilen = 0;
    _okunan = 0;
    _cumleler.clear();
    _liste = const [];
    _cevapBitti = false;
    state = state.copyWith(adim: SesliAdim.dusunuyor, duyulan: metin, okunan: '', seviye: 0);
    final denetleyici = ref.read(kocSohbetDenetleyiciProvider.notifier);
    // Kesilen önceki cevap daha kapanıyor olabilir.
    for (var i = 0; i < 50 && ref.read(kocSohbetDenetleyiciProvider).gonderiyor; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (tur != _tur) return;
    final basladi = ref.read(kocSohbetDeposuProvider);
    final once = {for (final m in await basladi.hepsi(kanal: null, son: 20)) m.id};
    await denetleyici.gonder(metin, sesli: true);
    if (tur != _tur) return;
    final d = ref.read(kocSohbetDenetleyiciProvider);
    if (d.hata != null) return durakla(d.hata);
    // Telefonun kendi cevabı akmaz, kaydedilir: okunacak metnin tamamı sohbettendir.
    final son = [
      for (final m in await basladi.hepsi(kanal: null, son: 20))
        if (!once.contains(m.id) && m.rol == 'koc' && m.kaynak != kocIslemKaynagi && m.kaynak != 'bildirim') m.metin,
    ].join('\n\n');
    if (tur != _tur) return;
    _cevapBitti = true;
    _okut(okunacakCumleler(son));
    if (_okunan >= _verilen) await _bitti();
  }

  /// Cevap akarken biten cümleler hemen okunur.
  void _akti(KocSohbetDurumu d) {
    if (_cevapBitti || !d.gonderiyor || d.akan.isEmpty || (state.adim != SesliAdim.dusunuyor && state.adim != SesliAdim.konusuyor)) return;
    _okut(okunacakCumleler(d.akan, suruyor: true));
  }

  void _okut(List<String> l) {
    var ortak = 0;
    while (ortak < l.length && ortak < _liste.length && l[ortak] == _liste[ortak]) {
      ortak++;
    }
    // Cevap baştan yazıldıysa (başka model devraldı) okunmuş cümleler yinelenmez.
    final bastan = ortak < _liste.length;
    final soylenen = _cumleler.values.toSet();
    for (final c in l.skip(ortak)) {
      if (bastan && soylenen.contains(c)) continue;
      final id = '$_tur-${_verilen++}';
      _cumleler[id] = c;
      if (state.adim != SesliAdim.konusuyor) state = state.copyWith(adim: SesliAdim.konusuyor, okunan: c);
      unawaited(_motor.oku(c, id));
    }
    _liste = l;
  }

  void _parcaBitti(SesOkundu o) {
    if (!o.id.startsWith('$_tur-')) return;
    _okunan++;
    if (o.dilYok && !state.sesYok) state = state.copyWith(sesYok: true);
    final sonraki = _cumleler['$_tur-$_okunan'];
    if (sonraki != null) state = state.copyWith(okunan: sonraki);
    if (_cevapBitti && _okunan >= _verilen) unawaited(_bitti());
  }

  Future<void> _bitti() async {
    // Ses yoksa cevap ekrandan okunur: hemen dinlemeye geçilmez.
    if (state.sesYok) return durakla('Telefonunda Türkçe okuma sesi yok; cevabı buradan oku.');
    await _dinle();
  }
}

final sesliSohbetProvider = NotifierProvider<SesliSohbet, SesliDurum>(SesliSohbet.new);
