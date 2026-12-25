/// Koç isteğinin kurucusu (saf Dart): hangi mesajlar, hangi roller, hangi bloklar.
library;

import 'coach_model.dart';
import 'koc_dosya.dart';
import 'koc_gizli.dart';
import 'koc_sistem_istemi.dart';

const istekSonMesaj = 8;

class KocMesaj {
  const KocMesaj({required this.id, required this.rol, required this.metin, required this.zaman, this.kaynak = 'ben', this.model, this.kanal = anaKanal, this.ekler = const []});
  final String id;

  /// `ogrenci` | `koc` | `ikinci_gorus`.
  final String rol;
  final String metin;
  final DateTime zaman;
  final String kaynak;
  final String? model;

  /// Sohbet kanalı: [anaKanal] ya da `koc_kanallar.id`.
  final String kanal;

  /// Ekli fotoğraflar: medya köküne göre göreli yollar (`koc/…`).
  final List<String> ekler;
}

/// Ek yollarının metinde görünen biçimi: koç bunu `ek_soru_kaydet`/`not_ekle`/`dosya_ac`
/// araçlarına verir. Kaydı olan dosya ([dosyalar]) adı, türü ve boyutuyla yazılır.
String eklerMetni(List<String> ekler, [Map<String, KocDosya> dosyalar = const {}]) => [
      for (final e in ekler) dosyalar[e]?.etiket ?? '[Ekli fotoğraf: $e]',
    ].join('\n');

/// Ana kanalın kimliği (satırı yok; `koc_sohbet.kanal` varsayılanı).
const anaKanal = 'ana';

class HakkimdaSatiri {
  const HakkimdaSatiri({required this.id, required this.metin, this.tur = 'olgu', this.sira = 0});
  final String id;
  final String metin;
  final String tur;
  final int sira;
}

String _hakkimdaBlogu(List<HakkimdaSatiri> h) {
  final s = [...h]..sort((a, b) => a.sira.compareTo(b.sira));
  if (s.isEmpty) return '## Hakkımda\n(henüz kayıt yok)';
  return '## Hakkımda\n${s.map((x) => '- ${x.metin}').join('\n')}';
}

/// Ana sohbet isteği. Gizli satırlar ve `ikinci_gorus` mesajları atılır; son [sonN] mesaj
/// alınır; ardışık aynı roller birleşir; ilk tur `user`, son tur `user` olur (sondaki Koç
/// mesajları, ilk öğrenci mesajından öncekiler atılır).
KocIstek kocIstekKur({
  required List<KocMesaj> gecmis,
  required String ozet,
  List<HakkimdaSatiri> hakkimda = const [],
  GizliKume gizli = const GizliKume.bos(),
  String? ekBaglam,
  int sonN = istekSonMesaj,
  Map<String, KocDosya> dosyalar = const {},
}) {
  final sirali = [
    for (final m in gecmis)
      if (m.rol != 'ikinci_gorus' && (m.rol == 'ogrenci' || m.rol == 'koc')) m,
  ]..sort((a, b) => a.zaman.compareTo(b.zaman));
  // Gizlenen öğrenci mesajının hemen ardından gelen Koç yanıtları da atılır (soruyu ele verir).
  final uygun = <KocMesaj>[];
  var gizliSoruSonrasi = false;
  for (final m in sirali) {
    final gizli1 = gizli.gizliMi('koc_sohbet', m.id);
    if (m.rol == 'ogrenci') {
      gizliSoruSonrasi = gizli1;
      if (!gizli1) uygun.add(m);
    } else if (!gizli1 && !gizliSoruSonrasi) {
      uygun.add(m);
    }
  }
  final son = uygun.length > sonN ? uygun.sublist(uygun.length - sonN) : uygun;
  final turlar = <KocTur>[];
  for (final m in son) {
    final rol = m.rol == 'ogrenci' ? 'user' : 'assistant';
    // Ekler metinde yol olarak yazar; görselleri yalnız son kullanıcı turunda gider (çağıran yükler).
    final metin = m.ekler.isEmpty ? m.metin : [if (m.metin.isNotEmpty) m.metin, eklerMetni(m.ekler, dosyalar)].join('\n');
    final ekler = rol == 'user' ? m.ekler : const <String>[];
    if (turlar.isNotEmpty && turlar.last.rol == rol) {
      final onceki = turlar.removeLast();
      turlar.add(KocTur(rol, '${onceki.metin}\n\n$metin', ekler: [...onceki.ekler, ...ekler]));
    } else {
      turlar.add(KocTur(rol, metin, ekler: ekler));
    }
  }
  while (turlar.isNotEmpty && turlar.first.rol != 'user') {
    turlar.removeAt(0);
  }
  while (turlar.isNotEmpty && turlar.last.rol != 'user') {
    turlar.removeLast();
  }
  final hak = [for (final h in hakkimda) if (!gizli.gizliMi('koc_hakkimda', h.id)) h];
  final ek = (ekBaglam ?? '').trim();
  return KocIstek(
    kurallar: kocSistemIstemi,
    degisken: '${_hakkimdaBlogu(hak)}\n\n$ozet${ek.isEmpty ? '' : '\n\n## Ek bağlam\n$ek'}',
    mesajlar: turlar,
  );
}

/// İkinci görüş: GEÇMİŞSİZ bağımsız istek (özet + öğrencinin son sorusu). Gizli olmayan olgular gider.
KocIstek kocIkinciGorusIstekKur({
  required String soru,
  required String ozet,
  List<HakkimdaSatiri> hakkimda = const [],
  GizliKume gizli = const GizliKume.bos(),
}) {
  final hak = [for (final h in hakkimda) if (!gizli.gizliMi('koc_hakkimda', h.id)) h];
  return KocIstek(
    kurallar: kocIkinciGorusIstemi,
    degisken: '${_hakkimdaBlogu(hak)}\n\n$ozet',
    mesajlar: [KocTur('user', soru)],
  );
}
