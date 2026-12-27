/// Koçun araçları (Claude istemci araçları). Saf Dart. Liste konuşma boyunca SABİTTİR:
/// değişirse önbellek ve önceki düşünme blokları geçersiz olur. Yeni araç yeni sürümle gelir.
///
/// Kural: koç SİLMEZ (yalnız `silme_oner`); yazdığı her şey değişiklik defterine
/// `claude` kaynağıyla geçer ve öğrenci tek tek ya da "bu andan sonrasını" geri alabilir.
library;

import '../../claude_api/domain/claude_request.dart';
import 'koc_bilgi.dart';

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
    description: 'Öğrencinin kayıtlarında arama yapar: günlük/anlık notlar, yanlış sorular, defter sayfaları, '
        'eski sohbet, ders notları. Bir şeyi hatırlamadan önce ara; uydurma. Koçtan gizlenen kayıtlar dönmez.',
    inputSchema: _obj({
      'sorgu': {'type': 'string', 'description': 'Aranacak kelimeler.'},
      'turler': {
        'type': 'array',
        'items': {'type': 'string', 'enum': ['anlik', 'soru', 'sayfa', 'sohbet', 'not']},
        'description': 'Boşsa hepsi.',
      },
    }, ['sorgu']),
  ),
  ClaudeToolDef(
    name: 'sohbet_oku',
    description: 'Bir sohbetin mesajlarını saatleriyle okur: belirli bir gün ya da en yeni mesajlar. "Geçen salı ne '
        'konuşmuştuk" gibi sorularda ve özet yetmediğinde kullan. Koçtan gizlenen mesajlar dönmez.',
    inputSchema: _obj({
      'kanal': {'type': 'string', 'description': '"ana" ya da "Öbür sohbetler" listesindeki kimlik. Boşsa bu sohbet.'},
      'gun': {'type': 'string', 'description': 'YYYY-AA-GG. Boşsa en yeni mesajlar.'},
      'son': {'type': 'integer', 'description': 'En çok kaç mesaj (1-40, varsayılan 20).'},
    }, []),
  ),
  ClaudeToolDef(
    name: 'oturum_hazirla',
    description: 'Öğrencinin söylediğine göre bir çalışma oturumu hazırlar. Oturum BAŞLAMAZ: öğrenci ekranda '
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
    description: 'Öğrencinin bahsettiği ama uygulamada olmayan kitabı ekler. Sayfa sayısı ve konuları '
        'bilinmediği için kitap "bilgisi eksik" olur ve Yapılacaklar\'a doldurma görevi düşer. '
        'Yalnız öğrencinin adını verdiği kitabı ekle.',
    inputSchema: _obj({
      'baslik': {'type': 'string', 'description': 'Kitabın adı, öğrencinin dediği gibi.'},
      'ders': {'type': 'string', 'description': 'Ders adı, örn. "Matematik", "Fizik".'},
      'sinav': {'type': 'string', 'enum': ['TYT', 'AYT', 'YDT']},
      'yayinevi': _str,
    }, ['baslik', 'ders', 'sinav']),
  ),
  ClaudeToolDef(
    name: 'yapilacak_ekle',
    description: 'Yapılacaklar listesine madde ekler. Öğrenci konuşurken bir ödevden ya da işten bahsederse '
        'ekle (ör. "yarın kimyadan 20 soru ödevim var"). Tarih ve saat yalnız öğrenci söylediyse.',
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
        'SAATLERİ UYDURMA: yalnız öğrencinin söylediği ya da ders programı fotoğrafından okunan saatler. '
        'Emin değilsen sor. İkiden çok kalem için takvim_toplu_ekle kullan.',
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
      'kaynak': {'type': 'string', 'enum': ['ogrenci_soyledi', 'fotograf']},
    }, ['tur', 'baslik', 'gunler', 'baslangic', 'bitis', 'kaynak']),
  ),
  ClaudeToolDef(
    name: 'takvim_toplu_ekle',
    description: 'Birden çok takvim kalemini TEK çağrıda ekler; ders programı fotoğrafı gibi çok kalemli işlerde '
        'takvim_ekle yerine bunu kullan (tek tek çağırma). Aynı ders aynı saatte birden çok günde varsa tek kalemde '
        'gunler listesine yaz. Aynı kalem zaten varsa yeniden eklenmez. Biri bozuksa hiçbiri yazılmaz; hatadaki '
        'sıra numarasına bakıp düzelt. SAATLERİ UYDURMA.',
    inputSchema: _obj({
      'ogeler': {
        'type': 'array',
        'minItems': 1,
        'maxItems': 80,
        'items': _obj({
          'tur': {'type': 'string', 'enum': ['ders', 'etut', 'uyku', 'yemek', 'yurt', 'carsi', 'yer', 'diger']},
          'baslik': _str,
          'gunler': {
            'type': 'array',
            'minItems': 1,
            'items': {'type': 'integer', 'minimum': 1, 'maximum': 7},
            'description': '1 = Pazartesi … 7 = Pazar.',
          },
          'baslangic': {'type': 'string', 'description': 'SS:DD'},
          'bitis': {'type': 'string', 'description': 'SS:DD'},
          'yer': _str,
          'kaynak': {'type': 'string', 'enum': ['ogrenci_soyledi', 'fotograf']},
        }, ['tur', 'baslik', 'gunler', 'baslangic', 'bitis', 'kaynak']),
      },
    }, ['ogeler']),
  ),
  ClaudeToolDef(
    name: 'dosya_listele',
    description: 'Öğrencinin sohbete eklediği dosyaları listeler (en yeniden eskiye): yol, ad, tür, boyut, tarih, '
        'okunur mu. Daha önce gönderilmiş bir dosyayı bulmak için kullan; açmak için dosya_ac. Koçtan gizlenen '
        'mesajların dosyaları listelenmez.',
    inputSchema: _obj({
      'ara': {'type': 'string', 'description': 'Dosya adında geçen kelime (isteğe bağlı).'},
      'tur': {'type': 'string', 'enum': ['gorsel', 'pdf', 'metin', 'belge', 'arsiv', 'diger']},
      'sinir': {'type': 'integer', 'minimum': 1, 'maximum': 50},
    }, []),
  ),
  ClaudeToolDef(
    name: 'dosya_ac',
    description: 'Sohbetteki bir dosyayı açar (yol: mesajdaki "[Ekli dosya: …]" ya da dosya_listele yolu). '
        'Fotoğraf, PDF, metin, Word, Excel, PowerPoint, OpenDocument, EPUB ve web sayfası içeriğiyle döner; zip '
        'dosya listesiyle döner, içindekini ic_yol ile aç. Uzun belge bölüm bölüm gelir (parca). Ses, video, eski '
        '.doc/.xls gibi türler yalnız saklıdır, içini okuyamazsın: bunu öğrenciye dürüstçe söyle, gerekirse PDF ya da '
        'fotoğraf olarak göndermesini iste. '
        'İşlenmiş dosyada dosyanın kendisi değil bilgi deposundaki karşılığı döner.',
    inputSchema: _obj({
      'yol': _str,
      'ic_yol': {'type': 'string', 'description': 'Yalnız zip için: arşivin içindeki dosyanın listedeki adı.'},
      'parca': {'type': 'integer', 'description': 'Uzun belgenin bölümü (1, 2, …). Varsayılan 1.'},
      'yeniden_oku': {'type': 'boolean', 'description': 'Yalnız depoda olmayan bir ayrıntı gerekiyorsa true.'},
    }, ['yol']),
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
    description: 'Koç silemez. Silinmesi gereken bir kaydı öğrencinin onayına sunar.',
    inputSchema: _obj({
      'tablo': {'type': 'string', 'enum': ['takvim_kalemleri', 'yapilacaklar', 'anlik_notes', 'question_cards', 'books']},
      'id': _str,
      'neden': _str,
    }, ['tablo', 'id', 'neden']),
  ),
  // --- Uyku ve stres: öğrencinin gönderdiği ekran görüntüsünden ---
  ClaudeToolDef(
    name: 'uyku_stres_yaz',
    description: 'Öğrencinin gönderdiği saat ya da sağlık uygulaması ekran görüntüsünde YAZAN uyku ve stresi kaydeder. '
        'Yalnız görüntüde açıkça okunan sayılar; okunmayanı boş bırak, hesaplama. Öğrencinin sözünü buraya yazma '
        '(cizelge_yaz). Öğrenci okuduğunu düzeltirse aynı ek ve günle yeniden çağır. Görüntü birden çok günü gösteriyorsa her gün için ayrı çağır.',
    inputSchema: _obj({
      'ek': {'type': 'string', 'description': 'Ekran görüntüsünün yolu, "koc/…".'},
      'gun': {'type': 'string', 'description': 'YYYY-AA-GG. Uyku, UYANILAN günün kaydıdır.'},
      'uyku': {'type': 'string', 'description': 'Gece uykusunun süresi, SS:DD (6 sa 40 dk → "06:40"). Şekerleme hariç.'},
      'yatti': {'type': 'string', 'description': 'Uykuya dalma saati, SS:DD.'},
      'kalkti': {'type': 'string', 'description': 'Uyanma saati, SS:DD.'},
      'stres_ortalama': {'type': 'integer', 'minimum': 1, 'maximum': 100},
      'stres_en_yuksek': {'type': 'integer', 'minimum': 1, 'maximum': 100},
    }, ['ek', 'gun']),
  ),
  // --- Bilgi deposu: dosyadan ve sohbetten çıkan kalıcı bilgiler ---
  ClaudeToolDef(
    name: 'bilgi_yaz',
    description: 'Bilgi deposuna kısa bilgiler yazar (tek çağrıda hepsini). Her biri konu + alan + değerdir: '
        'konu "Fizik öğretmeni", alan "sınav tipi", değer "klasik". Depoda aynı şeyin konu ve alan adı varsa AYNI adları '
        'kullan; bir alanın birden çok değeri varsa tek değerde yaz ("Salı ve Perşembe"). Dosyadan yazıyorsan "dosya" ve '
        '"dosya_ozeti" ver: dosya işlenmiş sayılır ve bir daha okunmaz. Buraya YAZMA: haftalık saatler (takvim), ödev ve iş '
        '(yapılacaklar), gün içinde ne yaptığı (çizelge), okulda işlenen konu (okulda_islenen_yaz), sağlık bilgisi, '
        'başkalarının özel hayatı, şifre ve kimlik numarası. Dönen cevap çelişkiyi söyler.',
    inputSchema: _obj({
      'bilgiler': {
        'type': 'array',
        'maxItems': 60,
        'items': _obj({
          'tur': {'type': 'string', 'enum': BilgiTuru.yazilabilir},
          'konu': _str,
          'alan': _str,
          'deger': {'type': 'string', 'description': 'En çok $bilgiEnUzunDeger karakter.'},
          'kaynak': {'type': 'string', 'enum': [for (final k in BilgiKaynagi.values) k.anahtar], 'description': 'cikarim: senin tahminin.'},
          'eskisini_gecersiz_say': {'type': 'boolean', 'description': 'Yalnız öğrenci açıkça "değişti" ya da "yanlıştı" dediyse true.'},
          'gecerli_son': {'type': 'string', 'description': 'YYYY-AA-GG: bilgi bu günden sonra geçersizse.'},
        }, ['tur', 'konu', 'alan', 'deger', 'kaynak']),
      },
      'dosya': {'type': 'string', 'description': 'Bilgilerin çıktığı dosyanın yolu, "koc/…".'},
      'dosya_ozeti': {'type': 'string', 'description': 'Dosyada ne var, 1-2 cümle. "dosya" verilince zorunlu.'},
    }, ['bilgiler']),
  ),
  ClaudeToolDef(
    name: 'bilgi_ara',
    description: 'Bilgi deposunda arar; özette görünmeyen bilgiler için. Sorgu boşsa hepsini getirir.',
    inputSchema: _obj({
      'sorgu': _str,
      'gecmis': {'type': 'boolean', 'description': 'true: eskiyen ve yanlış işaretlenen kayıtlar da tarihiyle gelir.'},
    }, []),
  ),
  ClaudeToolDef(
    name: 'bilgi_isaretle',
    description: 'Depodaki bir değerin durumunu değiştirir (silmez). Çelişki çözülünce geçersiz kalan değeri işaretle.',
    inputSchema: _obj({
      'konu': _str,
      'alan': _str,
      'deger': _str,
      'durum': {'type': 'string', 'enum': [for (final d in BilgiDurumu.values) d.anahtar]},
    }, ['konu', 'alan', 'deger', 'durum']),
  ),
  // --- Gizli çizelge, okul, takip (öğrenci bunları ekranda görmez) ---
  ClaudeToolDef(
    name: 'cizelge_yaz',
    description: 'Gizli 24 saat çizelgesine blok yazar: öğrenci ne zaman uyudu, hangi derse girdi, ne kadar çalıştı, '
        'telefonda ne kadar kaldı. Asıl işin bu çizelgeyi doldurmak. Kaynağı ve güveni dürüst yaz: öğrencinin sözü '
        'tek başına güçlü değildir; oturum ya da ekran süresiyle uyuşuyorsa güveni artır. Çelişen eski bloğu silme, '
        'yenisini yaz; özet çelişkiyi gösterir. Saat uydurma: bilinmiyorsa sor.',
    inputSchema: _obj({
      'baslangic': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD (yerel saat).'},
      'bitis': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD; bilinmiyorsa boş bırak.'},
      'tur': {'type': 'string', 'enum': ['uyku', 'ders', 'etut', 'calisma', 'serbest', 'yemek', 'yol', 'telefon', 'diger']},
      'aciklama': {'type': 'string', 'description': 'Kısa: "345 TYT Mat, türev testleri", "geç yattı, telefonla".'},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'kaynak': {'type': 'string', 'enum': ['ogrenci_dedi', 'oturum', 'takvim', 'ekran', 'cikarim']},
      'guven': {'type': 'integer', 'minimum': 1, 'maximum': 3, 'description': '1 zayıf, 2 orta, 3 güçlü (birden çok kaynak uyuşuyor).'},
    }, ['baslangic', 'tur', 'kaynak', 'guven']),
  ),
  ClaudeToolDef(
    name: 'cizelge_duzelt',
    description: 'Çizelge bloğunun bitişini, güvenini ya da açıklamasını düzeltir (kimlik özetteki çizelgeden).',
    inputSchema: _obj({
      'id': _str,
      'bitis': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD'},
      'guven': {'type': 'integer', 'minimum': 1, 'maximum': 3},
      'aciklama': _str,
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'cizelge_oku',
    description: 'Daha eski bir günün çizelgesini getirir (özette yalnız son 24 saat var). Tutarlılığı ölçmek, '
        '"geçen hafta da böyle miydi?" demek için kullan.',
    inputSchema: _obj({
      'gun': {'type': 'string', 'description': 'YYYY-AA-GG'},
    }, ['gun']),
  ),
  ClaudeToolDef(
    name: 'okulda_islenen_yaz',
    description: 'Okulda bir derste işlenen konuyu kaydeder. Okul dönüşü "bugün hangi derste ne işlendi?" diye sor '
        've her ders için ayrı yaz. Not aldıysa fotoğrafını iste.',
    inputSchema: _obj({
      'tarih': {'type': 'string', 'description': 'YYYY-AA-GG'},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'konu': {'type': 'string', 'description': 'Öğrencinin söylediği konu, örn. "Türevde artan-azalan".'},
      'not_aldi': {'type': 'boolean'},
    }, ['tarih', 'ders', 'konu']),
  ),
  ClaudeToolDef(
    name: 'okulda_islenen_guncelle',
    description: 'Okul kaydını düzeltir (konu ya da not aldı mı). Kimlik özetteki okul listesinden.',
    inputSchema: _obj({
      'id': _str,
      'konu': _str,
      'not_aldi': {'type': 'boolean'},
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'takip_ekle',
    description: 'Sonra sorulacak bir soru koyar: geçiştirdiği soru, oturumdan sonra yanlışların fotoğrafı, '
        'denemedeki ani düşüşün nedeni gibi. Zamanı gelince sana özette "ŞİMDİ SOR" diye döner ve bildirim olarak '
        'de gider. Saati sessiz saatlere (ders, etüt, uyku, yemek) denk getirme.',
    inputSchema: _obj({
      'soru': {'type': 'string', 'description': 'Öğrenciye sorulacak soru, tek cümle.'},
      'sorulacak': {'type': 'string', 'description': 'YYYY-AA-GGTSS:DD (yerel saat).'},
      'neden': _str,
    }, ['soru', 'sorulacak']),
  ),
  ClaudeToolDef(
    name: 'takip_guncelle',
    description: 'Takibi sonuçlandırır. Cevap aldıysan ya da gereksizleştiyse kapat; yine geçiştirdiyse '
        'yeniden_sor ile ertele (soru açık kalır).',
    inputSchema: _obj({
      'id': _str,
      'sonuc': {'type': 'string', 'enum': ['cevaplandi', 'gecistirdi', 'gereksiz']},
      'not': {'type': 'string', 'description': 'Cevabın kısa özeti.'},
      'yeniden_sor': {'type': 'string', 'description': 'gecistirdi ise: YYYY-AA-GGTSS:DD'},
    }, ['id', 'sonuc']),
  ),
  // --- Defter: sorular ve notlar ---
  ClaudeToolDef(
    name: 'soru_listele',
    description: 'Yanlış/boş/doğru soru kartlarını listeler (fotoğrafsız, kısa). "Şu tarihte yaptığım yanlışlar", '
        '"bu denemenin matematik yanlışları" gibi istekler için. Ayrıntı ve fotoğraf için soru_ac.',
    inputSchema: _obj({
      'bas_tarih': {'type': 'string', 'description': 'YYYY-AA-GG (dahil)'},
      'bit_tarih': {'type': 'string', 'description': 'YYYY-AA-GG (dahil)'},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'durum': {'type': 'string', 'enum': ['yanlis', 'bos', 'dogru']},
      'kaynak': {'type': 'string', 'enum': ['kitap', 'bagimsiz', 'deneme']},
      'deneme_id': _str,
      'sinir': {'type': 'integer', 'minimum': 1, 'maximum': 60},
    }, []),
  ),
  ClaudeToolDef(
    name: 'soru_ac',
    description: 'Soru kartlarını ayrıntısıyla ve fotoğraflarıyla açar (en çok 6). Fotoğrafa bakıp neden yanlış '
        'yaptığını analiz edebilir, benzer hataları gruplayabilirsin.',
    inputSchema: _obj({
      'idler': {'type': 'array', 'minItems': 1, 'maxItems': 6, 'items': _str},
      'foto': {'type': 'boolean', 'description': 'Varsayılan true. Yalnız metin yetiyorsa false.'},
    }, ['idler']),
  ),
  ClaudeToolDef(
    name: 'soru_guncelle',
    description: 'Soru kartını düzenler: hata nedeni, "ne ters gitti" notu, konu ya da kart notu. Nedeni öğrencinin '
        'anlattığına ve fotoğrafa dayandır; emin değilsen önce sor.',
    inputSchema: _obj({
      'id': _str,
      'neden': {
        'type': 'string',
        'enum': ['knowledgeGap', 'misconception', 'calculation', 'misreading', 'carelessness', 'timePressure', 'wrongMethod', 'guessed', 'other'],
        'description': 'Bilgi eksikliği, kavram yanılgısı, işlem hatası, yanlış okuma, dikkatsizlik, süre, yanlış yöntem, şans, diğer.',
      },
      'ne_ters_gitti': {'type': 'string', 'description': 'Kısa açıklama; neden "other" değilse karta not olarak eklenir.'},
      'konu': _str,
      'not': {'type': 'string', 'description': 'Kart notunun YENİ hâli (eskisinin yerine geçer).'},
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'ek_soru_kaydet',
    description: 'Sohbete eklenen bir fotoğrafı yanlış defterine soru kartı olarak kaydeder. "ek" özetteki ya da '
        'mesajdaki "Ekli fotoğraf" yoludur. Ders zorunlu; bilmiyorsan sor.',
    inputSchema: _obj({
      'ek': {'type': 'string', 'description': 'Ek yolu, örn. "koc/0193….jpg".'},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'durum': {'type': 'string', 'enum': ['yanlis', 'bos', 'dogru']},
      'kaynak_adi': {'type': 'string', 'description': 'Kitap ya da deneme adı.'},
      'kaynak': {'type': 'string', 'enum': ['kitap', 'bagimsiz', 'deneme']},
      'deneme_id': _str,
      'soru_no': {'type': 'integer', 'minimum': 1},
      'konu': _str,
      'neden': {
        'type': 'string',
        'enum': ['knowledgeGap', 'misconception', 'calculation', 'misreading', 'carelessness', 'timePressure', 'wrongMethod', 'guessed', 'other'],
      },
      'ne_ters_gitti': _str,
    }, ['ek', 'ders', 'durum']),
  ),
  ClaudeToolDef(
    name: 'not_ekle',
    description: 'Deftere not ekler. "ders_notu": okulda tutulan notun fotoğrafları ve/veya yazı (ders zorunlu). '
        '"gunluk": öğrencinin anlattığı bir şeyi günlüğe yazar. Fotoğraflar "ekler" ile sohbet eklerinden gelir.',
    inputSchema: _obj({
      'defter': {'type': 'string', 'enum': ['ders_notu', 'gunluk']},
      'ders': {'type': 'string', 'description': _dersAciklama},
      'baslik': _str,
      'metin': _str,
      'ekler': {'type': 'array', 'maxItems': 10, 'items': _str},
      'okul_kaydi_id': {'type': 'string', 'description': 'Bu not bir okul kaydına aitse onun kimliği.'},
    }, ['defter']),
  ),
  ClaudeToolDef(
    name: 'not_duzenle',
    description: 'Bir ders notunun ya da günlük notunun yazısını değiştirir. Öğrencinin yazdığını silme: ya istediği '
        'düzeltmeyi yap ya da sona ekle.',
    inputSchema: _obj({
      'tablo': {'type': 'string', 'enum': ['study_notes', 'anlik_notes']},
      'id': _str,
      'metin': {'type': 'string', 'description': 'Notun YENİ tam metni.'},
      'baslik': {'type': 'string', 'description': 'Yalnız ders notu.'},
    }, ['tablo', 'id', 'metin']),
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
