/// Koçun araçları (Claude istemci araçları). Saf Dart. Liste konuşma boyunca SABİTTİR:
/// değişirse önbellek ve önceki düşünme blokları geçersiz olur. Yeni araç yeni sürümle gelir.
///
/// Kural: koç SİLMEZ (yalnız `silme_oner`); yazdığı her şey değişiklik defterine
/// `claude` kaynağıyla geçer ve Ahmet tek tek ya da "bu andan sonrasını" geri alabilir.
library;

import '../../claude_api/domain/claude_request.dart';

Map<String, Object?> _obj(Map<String, Object?> props, List<String> required) => {
      'type': 'object',
      'properties': props,
      'required': required,
      'additionalProperties': false,
    };

const _str = {'type': 'string'};

const _dersAciklama = 'Ders adı, uygulamadaki biçimde: "TYT Matematik", "AYT Fizik", "TYT Türkçe" gibi.';

final List<ClaudeToolDef> kocAracTanimlari = [
  ClaudeToolDef(
    name: 'veri_ara',
    description: 'Ahmet\'in kayıtlarında arama yapar: günlük/anlık notlar, yanlış sorular, defter sayfaları, '
        'eski sohbet. Bir şeyi hatırlamadan önce ara; uydurma. Koçtan gizlenen kayıtlar dönmez.',
    inputSchema: _obj({
      'sorgu': {'type': 'string', 'description': 'Aranacak kelimeler.'},
      'turler': {
        'type': 'array',
        'items': {'type': 'string', 'enum': ['anlik', 'soru', 'sayfa', 'sohbet']},
        'description': 'Boşsa hepsi.',
      },
    }, ['sorgu']),
  ),
  ClaudeToolDef(
    name: 'oturum_hazirla',
    description: 'Ahmet\'in söylediğine göre bir çalışma oturumu hazırlar. Oturum BAŞLAMAZ: Ahmet ekranda '
        'BAŞLA\'ya basınca başlar. Kitap kimliğini özetten al; kitap yoksa önce kitap_ekle. '
        'Birden çok ders ve kitap olabilir.',
    inputSchema: _obj({
      'bolumler': {
        'type': 'array',
        'minItems': 1,
        'items': _obj({
          'baslik': {'type': 'string', 'description': 'Ekranda görünecek kısa ad, örn. "345 TYT Mat › Türev".'},
          'ders': {'type': 'string', 'description': _dersAciklama},
          'kitap_id': {'type': 'string', 'description': 'Özetteki kitap kimliği; kitapsızsa boş bırak.'},
          'etkinlik': {
            'type': 'string',
            'enum': ['soru', 'konu', 'video', 'tekrar', 'diger'],
          },
        }, ['baslik']),
      },
    }, ['bolumler']),
  ),
  ClaudeToolDef(
    name: 'kitap_ekle',
    description: 'Ahmet\'in bahsettiği ama uygulamada olmayan kitabı ekler. Sayfa sayısı ve konuları '
        'bilinmediği için kitap "bilgisi eksik" olur ve Yapılacaklar\'a doldurma görevi düşer. '
        'Yalnız Ahmet\'in adını verdiği kitabı ekle.',
    inputSchema: _obj({
      'baslik': {'type': 'string', 'description': 'Kitabın adı, Ahmet\'in dediği gibi.'},
      'ders': {'type': 'string', 'description': 'Ders adı, örn. "Matematik", "Fizik".'},
      'sinav': {'type': 'string', 'enum': ['TYT', 'AYT', 'YDT']},
      'yayinevi': _str,
    }, ['baslik', 'ders', 'sinav']),
  ),
  ClaudeToolDef(
    name: 'yapilacak_ekle',
    description: 'Yapılacaklar listesine madde ekler. Ahmet konuşurken bir ödevden ya da işten bahsederse '
        'ekle (ör. "yarın kimyadan 20 soru ödevim var"). Tarih ve saat yalnız Ahmet söylediyse.',
    inputSchema: _obj({
      'baslik': _str,
      'tur': {'type': 'string', 'enum': ['odev', 'gorev', 'eksik_bilgi']},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'son_tarih': {'type': 'string', 'description': 'YYYY-AA-GG'},
      'hatirlat': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD (yerel saat). Boş saatlere denk getir.'},
      'not': _str,
    }, ['baslik', 'tur']),
  ),
  ClaudeToolDef(
    name: 'yapilacak_guncelle',
    description: 'Yapılacak maddesini günceller: bitti/iptal işaretler ya da tarihini değiştirir. '
        'Kimliği özetteki listeden al.',
    inputSchema: _obj({
      'id': _str,
      'durum': {'type': 'string', 'enum': ['acik', 'bitti', 'iptal']},
      'baslik': _str,
      'son_tarih': {'type': 'string', 'description': 'YYYY-AA-GG; kaldırmak için "yok".'},
      'hatirlat': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD; kaldırmak için "yok".'},
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'takvim_ekle',
    description: 'Haftalık takvime kalem ekler (ders, etüt, uyku, yemek, yurt, çarşı izni, rutin yer). '
        'SAATLERİ UYDURMA: yalnız Ahmet\'in söylediği ya da ders programı fotoğrafından okunan saatler. '
        'Emin değilsen sor.',
    inputSchema: _obj({
      'tur': {'type': 'string', 'enum': ['ders', 'etut', 'uyku', 'yemek', 'yurt', 'carsi', 'yer', 'diger']},
      'baslik': _str,
      'gunler': {
        'type': 'array',
        'minItems': 1,
        'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
        'description': '1 = Pazartesi … 7 = Pazar.',
      },
      'baslangic': {'type': 'string', 'description': 'SS:DD'},
      'bitis': {'type': 'string', 'description': 'SS:DD; gece yarısını geçebilir (uyku).'},
      'yer': _str,
      'kaynak': {'type': 'string', 'enum': ['ahmet_soyledi', 'fotograf']},
    }, ['tur', 'baslik', 'gunler', 'baslangic', 'bitis', 'kaynak']),
  ),
  ClaudeToolDef(
    name: 'takvim_guncelle',
    description: 'Takvim kalemini değiştirir (kimlik özetteki takvimden). Silmek için silme_oner kullan.',
    inputSchema: _obj({
      'id': _str,
      'tur': {'type': 'string', 'enum': ['ders', 'etut', 'uyku', 'yemek', 'yurt', 'carsi', 'yer', 'diger']},
      'baslik': _str,
      'gunler': {
        'type': 'array',
        'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
      },
      'baslangic': _str,
      'bitis': _str,
      'yer': _str,
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'etiket_ekle',
    description: 'Bir günlük notuna ya da yanlış soruya etiket ekler (defterde menüler etiketlerdir). '
        'Mevcut etiketleri tercih et.',
    inputSchema: _obj({
      'tablo': {'type': 'string', 'enum': ['anlik_notes', 'question_cards']},
      'id': _str,
      'etiketler': {'type': 'array', 'minItems': 1, 'items': _str},
    }, ['tablo', 'id', 'etiketler']),
  ),
  ClaudeToolDef(
    name: 'silme_oner',
    description: 'Koç silemez. Silinmesi gereken bir kaydı Ahmet\'in onayına sunar.',
    inputSchema: _obj({
      'tablo': {'type': 'string', 'enum': ['takvim_kalemleri', 'yapilacaklar', 'anlik_notes', 'question_cards', 'books']},
      'id': _str,
      'neden': _str,
    }, ['tablo', 'id', 'neden']),
  ),
];

/// "YYYY-AA-GG" → yerel gece yarısı. Geçersizse null.
DateTime? tarihCoz(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  final d = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  return d.month == int.parse(m.group(2)!) ? d : null;
}

/// "YYYY-AA-GGTSS:DD" (ya da boşluklu) → yerel zaman. Geçersizse null.
DateTime? zamanCoz(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})$').firstMatch(s.trim());
  if (m == null) return null;
  final ay = int.parse(m.group(2)!);
  final d = DateTime(int.parse(m.group(1)!), ay, int.parse(m.group(3)!), int.parse(m.group(4)!), int.parse(m.group(5)!));
  return d.month == ay && d.hour == int.parse(m.group(4)!) ? d : null;
}
