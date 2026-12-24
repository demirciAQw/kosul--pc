/// Bilgi deposunu Claude'dan bağımsız, düz bir dosyaya çevirir (saf Dart).
///
/// Biçim JSONL: her satır tek başına okunabilen bir JSON nesnesi, `tur` alanı ne olduğunu söyler.
/// Yerel bir model, bir Python betiği ya da bir arama dizini (vektörler) bu dosyadan kurulabilir.
library;

import 'dart:convert';

import '../../takvim/domain/takvim.dart';
import 'koc_bilgi.dart';
import 'koc_cizelge.dart';

const bilgiAktarmaSurumu = 1;

String _gun(DateTime t) => t.toIso8601String().substring(0, 10);

/// Verilen listeler GİZLİSİZ gelmelidir (çağıran süzer).
String bilgiJsonl({
  required DateTime simdi,
  required List<BilgiGozlemi> gozlemler,
  List<TakvimKalemi> takvim = const [],
  List<OkulKaydi> okul = const [],
  List<CizelgeKaydi> cizelge = const [],
}) {
  final satirlar = <Map<String, Object?>>[
    {
      'tur': 'baslik',
      'surum': bilgiAktarmaSurumu,
      'uygulama': 'Koçum',
      'zaman': simdi.toIso8601String(),
      'aciklama': 'bilgi: bugün geçerli, güveni hesaplanmış bilgi. gozlem: ham kayıt (eskiyen ve yanlış işaretlenenler dahil). '
          'takvim: haftalık plan. okul: okulda işlenen konu. cizelge: gün içinde ne zaman ne yapıldı. guven 1 zayıf, 3 güçlü.',
    },
    for (final a in bilgiDerle(gozlemler, simdi))
      for (final d in a.degerler)
        {
          'tur': 'bilgi',
          'kategori': a.tur.anahtar,
          'konu': a.konu,
          'alan': a.alan,
          'deger': d.deger,
          'guven': d.guven,
          'celiski': a.celiski,
          'kaynaklar': [for (final k in d.kaynaklar) k.anahtar],
          'ilk': d.ilk.toIso8601String(),
          'son': d.son.toIso8601String(),
          'gozlem_sayisi': d.adet,
        },
    for (final g in gozlemler)
      {
        'tur': 'gozlem',
        'id': g.id,
        'kategori': g.tur.anahtar,
        'konu': g.konu,
        'alan': g.alan,
        'deger': g.deger,
        'kaynak': g.kaynak.anahtar,
        'durum': g.durum.anahtar,
        'zaman': g.zaman.toIso8601String(),
        if (g.yol != null) 'dosya': g.yol,
        if (g.gecerliSon != null) 'gecerli_son': _gun(g.gecerliSon!),
      },
    for (final k in takvim)
      {
        'tur': 'takvim',
        'kategori': k.tur.anahtar,
        'baslik': k.baslik,
        'gunler': maskeGunleri(k.gunler),
        'baslangic': saatMetni(k.baslangicDk),
        'bitis': saatMetni(k.bitisDk),
        if (k.yer != null) 'yer': k.yer,
      },
    for (final o in okul) {'tur': 'okul', 'tarih': _gun(o.tarih), 'ders': o.ders, 'konu': o.konu, if (o.notAldi != null) 'not_aldi': o.notAldi},
    for (final c in cizelge)
      {
        'tur': 'cizelge',
        'kategori': c.tur.anahtar,
        'baslangic': c.baslangic.toIso8601String(),
        if (c.bitis != null) 'bitis': c.bitis!.toIso8601String(),
        if (c.ders != null) 'ders': c.ders,
        if (c.aciklama.isNotEmpty) 'aciklama': c.aciklama,
        'kaynak': c.kaynak.anahtar,
        'guven': c.guven,
      },
  ];
  return '${satirlar.map(jsonEncode).join('\n')}\n';
}
