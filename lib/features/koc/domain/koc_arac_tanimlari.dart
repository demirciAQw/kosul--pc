/// Koçun araçları ve kayıtları. Saf Dart. Listeler konuşma boyunca SABİTTİR (değişirse önbellek
/// geçersiz olur); yenisi yeni sürümle gelir.
///
/// İki tür vardır:
/// - [kocOkumaAraclari]: sonucu gereken okumalar (cevabı ikinci istekle döner). Claude'a tek araç gider
///   ([kocOkuAraci]); okunabileceklerin kısa listesi kurallardadır ([okumaSozdizimiSec]): on iki ayrı şema
///   her istekte üç kat token tutuyordu.
/// - [kocKayitTanimlari]: yazmalar. Şemaları İSTEĞE GİRMEZ; koç bunları yanıtının sonundaki `<kayit>`
///   bölümüne yazar ([kayitSozdizimi]), telefon şemaya göre denetleyip çalıştırır. Kayıt için ikinci
///   istek gitmez.
///
/// Kural: koç SİLMEZ (yalnız `silme_oner`); yazdığı her şey değişiklik defterine `claude` kaynağıyla
/// geçer ve öğrenci tek tek ya da "bu andan sonrasını" geri alabilir.
///
/// Açıklamalar İngilizcedir: aynı anlam Türkçeye göre belirgin az token tutar.
library;

import '../../claude_api/domain/claude_request.dart';
import '../../takvim/domain/calisma_saatleri.dart' show PlanDurumu;
import 'koc_bilgi.dart';
import 'koc_gorev.dart';
import 'koc_gunluk.dart';
import 'koc_tablo.dart';

Map<String, Object?> _obj(Map<String, Object?> props, [List<String> required = const []]) => {
      'type': 'object',
      'properties': props,
      'required': required,
      'additionalProperties': false,
    };

const _str = {'type': 'string'};
const _bool = {'type': 'boolean'};
Map<String, Object?> _s(String d) => {'type': 'string', 'description': d};
Map<String, Object?> _e(List<String> l, [String? d]) => {'type': 'string', 'enum': l, if (d != null) 'description': d};
Map<String, Object?> _i([int? min, int? max, String? d]) =>
    {'type': 'integer', if (min != null) 'minimum': min, if (max != null) 'maximum': max, if (d != null) 'description': d};
Map<String, Object?> _l(Map<String, Object?> items, {int? min, int? max}) => {'type': 'array', 'items': items, if (min != null) 'minItems': min, if (max != null) 'maxItems': max};

const _gun = {'type': 'string', 'description': 'DATE'};
const _an = {'type': 'string', 'description': 'DATETIME'};
const _saat = {'type': 'string', 'description': 'HH:MM'};

const _hatalar = ['knowledgeGap', 'misconception', 'calculation', 'misreading', 'carelessness', 'timePressure', 'wrongMethod', 'guessed', 'other'];
const _takvimTurleri = ['ders', 'etut', 'uyku', 'yemek', 'yurt', 'carsi', 'yer', 'diger'];

/// Sonucu koça dönen okuma araçları.
final List<ClaudeToolDef> kocOkumaAraclari = [
  ClaudeToolDef(
    name: 'veri_ara',
    description: 'Search the student\'s notes, wrong questions, notebook pages, old chats and lesson notes by words. Search before claiming to remember.',
    inputSchema: _obj({
      'sorgu': _str,
      'turler': _l(_e(['anlik', 'soru', 'sayfa', 'sohbet', 'not'])),
    }, ['sorgu']),
  ),
  ClaudeToolDef(
    name: 'sohbet_oku',
    description: 'Read a chat with times: one day (gun) or the newest messages.',
    inputSchema: _obj({
      'kanal': _s('"ana" or an id from "Öbür sohbetler"; default this chat'),
      'gun': _gun,
      'son': _i(1, 40, 'max messages, default 20'),
    }),
  ),
  ClaudeToolDef(
    name: 'soru_listele',
    description: 'List question cards as one short line each (topic | skill | mistake | what it asks), no photos. '
        '"ara" matches topic, skill, mistake type and summary, so past mistakes on a topic are found cheaply.',
    inputSchema: _obj({
      'ara': _str,
      'ders': _str,
      'durum': _e(['yanlis', 'bos', 'dogru']),
      'bas_tarih': _gun,
      'bit_tarih': _gun,
      'kaynak': _e(['kitap', 'bagimsiz', 'deneme']),
      'deneme_id': _str,
      'sinir': _i(1, 60),
    }),
  ),
  ClaudeToolDef(
    name: 'soru_ac',
    description: 'Open up to 6 question cards in detail, with photos unless foto is false. Photos cost a lot: open only the ones you will discuss.',
    inputSchema: _obj({'idler': _l(_str, min: 1, max: 6), 'foto': _bool}, ['idler']),
  ),
  ClaudeToolDef(
    name: 'gunluk_oku',
    description: 'Past days: per day and lesson what was taught, done, not done. bas = bit gives that whole day as the hour-by-hour timeline. Default the last 7 days.',
    inputSchema: _obj({'bas': _gun, 'bit': _s('DATE, max 31 days'), 'ders': _str}),
  ),
  ClaudeToolDef(
    name: 'konu_durumu',
    description: 'Topic state from all records (school, sessions, wrong questions, mock exams, book tests): taught but still wrong, taught but not studied, '
        'no questions at all, recovering. Also names an unsolved book test and, with konu, what the MEB textbooks say: content, prerequisites, common mistakes, page.',
    inputSchema: _obj({'ders': _str, 'konu': _str}),
  ),
  ClaudeToolDef(
    name: 'dosya_listele',
    description: 'List files sent in chats, newest first.',
    inputSchema: _obj({
      'ara': _s('word in the file name'),
      'tur': _e(['gorsel', 'pdf', 'metin', 'belge', 'arsiv', 'diger']),
      'sinir': _i(1, 50),
    }),
  ),
  ClaudeToolDef(
    name: 'dosya_ac',
    description: 'Open a file by path: photo, PDF, text, docx, xlsx, pptx, OpenDocument, EPUB, web page. A zip returns its list; open one inside with ic_yol. '
        'Long documents come in parts. A processed file returns its stored facts instead; use yeniden_oku only for a detail missing there.',
    inputSchema: _obj({'yol': _str, 'ic_yol': _str, 'parca': _i(), 'yeniden_oku': _bool}, ['yol']),
  ),
  ClaudeToolDef(
    name: 'tablo_oku',
    description: 'Rows of one table, newest first, with averages: uyku, okul, dyk_etut, bos_zaman (with the phone\'s own measurement) or one from "Tabloların". Default the last 30 days.',
    inputSchema: _obj({'tablo': _str, 'bas': _gun, 'bit': _gun, 'etiket': _str}, ['tablo']),
  ),
  ClaudeToolDef(
    name: 'bilgi_ara',
    description: 'Search the fact store for facts not shown in the context; an empty query returns all. gecmis adds outdated and wrong values.',
    inputSchema: _obj({'sorgu': _str, 'gecmis': _bool}),
  ),
  ClaudeToolDef(
    name: 'kayit_oku',
    description: 'Records the context does not show: denemeler = mock exams, newest first, net per lesson (their id is deneme_id); yapilacaklar = finished and cancelled tasks; '
        'kitaplar = tests solved per book topic. ara = word in the title, lesson or topic.',
    inputSchema: _obj({'bolum': _e(['denemeler', 'yapilacaklar', 'kitaplar']), 'ara': _str}, ['bolum']),
  ),
];

/// Web araması ayrı durur: Ayarlar'dan kapatılınca listeye hiç girmez.
final kocWebAraci = ClaudeToolDef(
  name: 'web_ara',
  description: 'Ask the web one thing that is current or that you are not sure of: exam dates and rules (ÖSYM, MEB), university scores and quotas, news, a book. '
      'Not for solving questions, settled knowledge or the student\'s own records. soru = one complete Turkish question that stands alone, '
      'with nothing about the student: no name, school, teacher, health, marks or timetable. Returns a short answer; it costs money, so ask once and well.',
  inputSchema: _obj({'soru': _str}, ['soru']),
);

/// Koçun isteğe giren tek aracı: adını ve alanlarını kurallardaki listeden alır. Girdiyi telefon asıl
/// şemayla denetler ([kocOkumaTanimi]).
final kocOkuAraci = ClaudeToolDef(
  name: 'oku',
  description: 'Read one thing from the phone. ad and the fields of girdi are in the "Reading" list of the rules.',
  inputSchema: _obj({'ad': _str, 'girdi': {'type': 'object'}}, ['ad']),
);

List<ClaudeToolDef> kocAraclarListesi() => [kocOkuAraci];

/// `oku` çağrısının asıl adı ve girdisi; başka araçta olduğu gibi döner.
({String ad, Map<String, Object?> girdi}) okumaCoz(String ad, Map<String, Object?> girdi) => ad != kocOkuAraci.name
    ? (ad: ad, girdi: girdi)
    : (ad: '${girdi['ad'] ?? ''}'.trim(), girdi: girdi['girdi'] is Map ? (girdi['girdi'] as Map).cast<String, Object?>() : const {});

ClaudeToolDef? kocOkumaTanimi(String ad) => [...kocOkumaAraclari, kocWebAraci].where((t) => t.name == ad).firstOrNull;

/// Kurallarda her istekte duran okumaların kısa açıklaması; uzunu araç tanımındadır.
const _kisaOkuma = {
  'veri_ara': "words in the student's notes, wrong questions, old chats. Search before claiming to remember",
  'sohbet_oku': 'a chat with times, also the general ones',
  'gunluk_oku': 'past days: taught, done, not done; bas = bit gives that day hour by hour',
  'konu_durumu': 'one topic from all records, and with konu what the MEB textbooks say about it',
  'bilgi_ara': 'facts not shown in the context; empty query = all',
  'kayit_oku': 'mock exams with nets, finished tasks, tests solved per book',
};

/// Adı verilen okumaların sözdizimi, şemadan üretilir.
String okumaSozdizimiSec(Set<String> adlar, {bool kisa = false}) => [
      for (final t in [...kocOkumaAraclari, kocWebAraci])
        if (adlar.contains(t.name)) '- ${t.name} ${_alanlar(t.inputSchema)}: ${(kisa ? _kisaOkuma[t.name] : null) ?? t.description}',
    ].join('\n');

/// `<kayit>` ile yazılanlar.
final List<ClaudeToolDef> kocKayitTanimlari = [
  ClaudeToolDef(
    name: 'yapilacak_ekle',
    description: 'task or homework they mention; dates only if said. her_gun = daily until due. Reminders come by themselves; hatirlat only for an exact time',
    inputSchema: _obj({
      'baslik': _str,
      'tur': _e(['odev', 'gorev', 'eksik_bilgi']),
      'ders': _str,
      'baslangic': _gun,
      'son_tarih': _gun,
      'her_gun': _bool,
      'hatirlat': _an,
      'not': _str,
    }, ['baslik', 'tur']),
  ),
  ClaudeToolDef(
    name: 'yapilacak_guncelle',
    description: 'bugun_yapildi ticks today on a daily task; a date "yok" clears it',
    inputSchema: _obj({
      'id': _str,
      'durum': _e(['acik', 'bitti', 'iptal']),
      'bugun_yapildi': _bool,
      'baslik': _str,
      'baslangic': _gun,
      'son_tarih': _gun,
      'her_gun': _bool,
      'hatirlat': _an,
      'hatirlatma': _bool,
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'uzun_gorev_yaz',
    description: 'long-term goal or project of weeks or months (finish a book, a project, close a topic list); daily homework goes to yapilacak_ekle. '
        'Without id a new one: baslik and 2-6 small adimlar. With id: adim_bitti = number of the finished step, adimlar replaces the unfinished steps (only when you re-plan together), '
        'gelisme = one short progress note, bekledigi = what it waits for with durum bekliyor',
    inputSchema: _obj({
      'id': _str,
      'baslik': _str,
      'ders': _str,
      'son_tarih': _gun,
      'adimlar': _l(_str, max: 20),
      'adim_bitti': _i(1),
      'durum': _e(['suruyor', 'bekliyor', 'bitti', 'iptal']),
      'bekledigi': _str,
      'gelisme': _str,
    }),
  ),
  ClaudeToolDef(
    name: 'takvim_toplu_ekle',
    description: 'weekly calendar items, all in one record; same lesson at the same hour on several days = one item. gunler 1=Mon…7=Sun. Never invent hours',
    inputSchema: _obj({
      'ogeler': _l(
          _obj({
            'tur': _e(_takvimTurleri),
            'baslik': _str,
            'gunler': _l(_i(1, 7), min: 1),
            'baslangic': _saat,
            'bitis': _saat,
            'yer': _str,
            'kaynak': _e(['ogrenci_soyledi', 'fotograf']),
          }, ['tur', 'baslik', 'gunler', 'baslangic', 'bitis', 'kaynak']),
          min: 1,
          max: 80),
    }, ['ogeler']),
  ),
  ClaudeToolDef(
    name: 'takvim_guncelle',
    description: 'change one calendar item',
    inputSchema: _obj({'id': _str, 'tur': _e(_takvimTurleri), 'baslik': _str, 'gunler': _l(_i(1, 7)), 'baslangic': _saat, 'bitis': _saat, 'yer': _str}, ['id']),
  ),
  ClaudeToolDef(
    name: 'calisma_yaz',
    description: 'what a study slot is for (ne) or how it went (durum, sonuc). id from "Çalışma saatleri" for an existing slot; without id a one-off study is planned and needs baslangic, bitis',
    inputSchema: _obj({
      'gun': _gun,
      'id': _str,
      'baslangic': _saat,
      'bitis': _saat,
      'ne': _s('short, concrete: "Türev testi 5-6"'),
      'ders': _str,
      'kitap': _s('book id or name'),
      'durum': _e([for (final d in PlanDurumu.values) d.anahtar]),
      'sonuc': _str,
    }, ['gun']),
  ),
  ClaudeToolDef(
    name: 'alarm_kur',
    description: 'zaman once, or saat + gunler weekly. istendi true when the student asked for it or agreed: it is set at once, no confirmation. '
        'Without it the phone asks them Yes or No. id (from "Alarmlar") changes or switches an existing one, only when asked (istendi true). '
        'Study slots get their alarms by themselves, so add one for them only if asked',
    inputSchema: _obj({
      'id': _str,
      'tur': _e(['uyanma', 'ders', 'diger']),
      'zaman': _an,
      'saat': _saat,
      'gunler': _l(_i(1, 7)),
      'metin': _str,
      'istendi': _bool,
      'durum': _e(['acik', 'kapali']),
    }),
  ),
  ClaudeToolDef(
    name: 'oturum_hazirla',
    description: 'prepare a study session; the student starts it with BAŞLA',
    inputSchema: _obj({
      'bolumler': _l(
          _obj({
            'baslik': _s('"345 TYT Mat › Türev"'),
            'ders': _str,
            'kitap': _s('book id or name'),
            'etkinlik': _e(['soru', 'konu', 'video', 'tekrar', 'diger']),
          }, ['baslik']),
          min: 1),
    }, ['bolumler']),
  ),
  ClaudeToolDef(
    name: 'kitap_ekle',
    description: 'a book the student names that is not in the app; a task to fill in its details follows by itself',
    inputSchema: _obj({'baslik': _str, 'ders': _s('"Fizik"'), 'sinav': _e(['TYT', 'AYT', 'YDT']), 'yayinevi': _str}, ['baslik', 'ders', 'sinav']),
  ),
  ClaudeToolDef(
    name: 'soru_kaydet',
    description: 'one question into the question notebook: ek for a photo or PDF, or metin (the whole question with its options) if they typed it. kutu = where that question alone sits, [left, top, right, bottom] in thousandths of the image '
        'width and height, including its figure and options; the phone cuts it out. durum bos if they could not solve it or did not say. '
        'beceri, hata, ozet are your own index: skill tested, kind of slip, what it asks, a few words each',
    inputSchema: _obj({
      'ek': _s('attachment path'),
      'metin': _s('only without ek'),
      'sayfa': _i(1, null, 'PDF page'),
      'kutu': _l(_i(0, 1000), min: 4, max: 4),
      'ders': _str,
      'durum': _e(['yanlis', 'bos', 'dogru']),
      'konu': _str,
      'beceri': _str,
      'hata': _str,
      'ozet': _str,
      'neden': _e(_hatalar),
      'ne_ters_gitti': _str,
      'dogru_cevap': _str,
      'verilen_cevap': _str,
      'kaynak_adi': _s('book or exam name'),
      'kaynak': _e(['kitap', 'bagimsiz', 'deneme']),
      'deneme_id': _str,
      'soru_no': _i(1),
      'etiketler': _l(_str, max: 3),
      'test': _s('name of the test it belongs to'),
    }, ['ders', 'durum', 'konu', 'ozet']),
  ),
  ClaudeToolDef(
    name: 'soru_guncelle',
    description: 'reason from what the student said and the photo. Fill beceri, hata, ozet when a card has none. not replaces the card note',
    inputSchema: _obj({
      'id': _str,
      'durum': _e(['yanlis', 'bos', 'dogru']),
      'neden': _e(_hatalar),
      'ne_ters_gitti': _str,
      'konu': _str,
      'beceri': _str,
      'hata': _str,
      'ozet': _str,
      'dogru_cevap': _str,
      'not': _str,
      'etiketler': _l(_str, max: 3),
      'test': _s('name of the test it belongs to'),
      'cozum': _s('a further solution in text'),
      'ek': _s('attachment path of another photo of this question'),
      'ek_tur': _e(['soru', 'cozum']),
    }, ['id']),
  ),
  ClaudeToolDef(
    name: 'soru_goster',
    description: 'put question cards on the student\'s screen above the chat to go through together; sec = the one you talk about now',
    inputSchema: _obj({'idler': _l(_str, min: 1, max: 40), 'sec': _str, 'baslik': _str}, ['idler']),
  ),
  ClaudeToolDef(
    name: 'etiket_ekle',
    description: 'tags on a note or question card; prefer existing tags',
    inputSchema: _obj({'tablo': _e(['anlik_notes', 'question_cards']), 'id': _str, 'etiketler': _l(_str, min: 1)}, ['tablo', 'id', 'etiketler']),
  ),
  ClaudeToolDef(
    name: 'not_ekle',
    description: 'ders_notu: school note from photos and/or text (ders required); gunluk: something told, into their diary',
    inputSchema: _obj({'defter': _e(['ders_notu', 'gunluk']), 'ders': _str, 'baslik': _str, 'metin': _str, 'ekler': _l(_str, max: 10), 'okul_kaydi_id': _str}, ['defter']),
  ),
  ClaudeToolDef(
    name: 'not_duzenle',
    description: 'metin is the full new text; keep what the student wrote',
    inputSchema: _obj({'tablo': _e(['study_notes', 'anlik_notes']), 'id': _str, 'metin': _str, 'baslik': _str}, ['tablo', 'id', 'metin']),
  ),
  ClaudeToolDef(
    name: 'silme_oner',
    description: 'you cannot delete; this asks the student',
    inputSchema: _obj({'tablo': _e(['takvim_kalemleri', 'yapilacaklar', 'anlik_notes', 'question_cards', 'books']), 'id': _str, 'neden': _str}, ['tablo', 'id', 'neden']),
  ),
  // --- Sessiz kayıtlar ---
  ClaudeToolDef(
    name: 'gunluk_yaz',
    description: 'SILENT. your calendar, one short line; tur gun = how the day went',
    inputSchema: _obj({
      'gun': _gun,
      'ders': _str,
      'konu': _str,
      'tur': _e([for (final t in GunlukTuru.values) t.anahtar]),
      'metin': _str,
      'kaynak': _e([for (final k in GunlukKaynagi.values) k.anahtar]),
    }, ['gun', 'tur', 'metin', 'kaynak']),
  ),
  ClaudeToolDef(
    name: 'okulda_islenen_yaz',
    description: 'SILENT. topic taught at school (dyk: in DYK or a course); id corrects that entry',
    inputSchema: _obj({'tarih': _gun, 'ders': _str, 'konu': _str, 'dyk': _bool, 'saat': _s('HH:MM-HH:MM'), 'not_aldi': _bool, 'id': _str}),
  ),
  ClaudeToolDef(
    name: 'cizelge_yaz',
    description: 'SILENT. timeline block for what no other record holds (study outside the app, rest, travel). guven 1 weak, 2 medium, 3 several sources agree',
    inputSchema: _obj({
      'baslangic': _an,
      'bitis': _an,
      'tur': _e(['uyku', 'ders', 'etut', 'calisma', 'serbest', 'yemek', 'yol', 'telefon', 'diger']),
      'aciklama': _str,
      'ders': _str,
      'kaynak': _e(['ogrenci_dedi', 'oturum', 'takvim', 'ekran', 'cikarim']),
      'guven': _i(1, 3),
    }, ['baslangic', 'tur', 'kaynak', 'guven']),
  ),
  ClaudeToolDef(
    name: 'cizelge_duzelt',
    description: 'SILENT.',
    inputSchema: _obj({'id': _str, 'baslangic': _an, 'bitis': _an, 'guven': _i(1, 3), 'aciklama': _str}, ['id']),
  ),
  ClaudeToolDef(
    name: 'takip_ekle',
    description: 'SILENT. a question to ask later, not during lessons, study, meals or sleep',
    inputSchema: _obj({'soru': _str, 'sorulacak': _an, 'neden': _str}, ['soru', 'sorulacak']),
  ),
  ClaudeToolDef(
    name: 'takip_guncelle',
    description: 'SILENT. yeniden_sor with gecistirdi',
    inputSchema: _obj({'id': _str, 'sonuc': _e(['cevaplandi', 'gecistirdi', 'gereksiz']), 'not': _str, 'yeniden_sor': _an}, ['id', 'sonuc']),
  ),
  ClaudeToolDef(
    name: 'bilgi_yaz',
    description: 'SILENT. lasting facts ("Fizik öğretmeni", "sınav tipi", "klasik"); reuse existing konu and alan names. dosya + dosya_ozeti mark a file as processed. '
        'Never tasks, day events, school topics, health, others\' private life, passwords or ID numbers',
    inputSchema: _obj({
      'bilgiler': _l(
          _obj({
            'tur': _e(BilgiTuru.yazilabilir),
            'konu': _str,
            'alan': _str,
            'deger': _s('max $bilgiEnUzunDeger chars'),
            'kaynak': _e([for (final k in BilgiKaynagi.values) k.anahtar]),
            'eskisini_gecersiz_say': _b('only if they said it changed'),
            'gecerli_son': _gun,
          }, ['tur', 'konu', 'alan', 'deger', 'kaynak']),
          max: 60),
      'dosya': _str,
      'dosya_ozeti': _str,
    }, ['bilgiler']),
  ),
  ClaudeToolDef(
    name: 'bilgi_isaretle',
    description: 'SILENT.',
    inputSchema: _obj({'konu': _str, 'alan': _str, 'deger': _str, 'durum': _e([for (final d in BilgiDurumu.values) d.anahtar])}, ['konu', 'alan', 'deger', 'durum']),
  ),
  ClaudeToolDef(
    name: 'uyku_stres_yaz',
    description: 'sleep the student tells, or numbers readable in a watch or health app screenshot (then ek); one record per day. gun = the day they woke up, verim = sleep efficiency or score',
    inputSchema: _obj({
      'ek': _str,
      'gun': _gun,
      'uyku': _s('duration HH:MM'),
      'verim': _i(1, 100),
      'yatti': _saat,
      'kalkti': _saat,
      'stres_ortalama': _i(1, 100),
      'stres_en_yuksek': _i(1, 100),
    }, ['gun']),
  ),
  // --- Görevler ve tablolar ---
  ClaudeToolDef(
    name: 'tablo_kur',
    description: 'a new table when they want to track something new; agree on few columns first, the day is always there. soru + an: the phone asks for it daily by itself. With id: new columns are added, durum arsiv hides it',
    inputSchema: _obj({
      'id': _str,
      'ad': _str,
      'aciklama': _str,
      'sutunlar': _l(_obj({'ad': _str, 'tur': _e([for (final t in SutunTuru.values) t.anahtar]), 'birim': _str, 'secenekler': _l(_str)}, ['ad', 'tur']), max: tabloEnCokSutun),
      'soru': _str,
      'an': _e([for (final a in GorevAni.values) a.anahtar]),
      'gunler': _l(_i(1, 7)),
      'durum': _e(['acik', 'arsiv']),
    }),
  ),
  ClaudeToolDef(
    name: 'tablo_yaz',
    description: 'SILENT. one row of bos_zaman (Ne, Süre) or of a table you opened; with id it corrects that row. uyku, okul, dyk_etut fill from their own records',
    inputSchema: _obj({'tablo': _str, 'gun': _gun, 'degerler': {'type': 'object', 'description': '{"column": value}'}, 'etiketler': _l(_str), 'id': _str}, ['tablo', 'gun', 'degerler']),
  ),
  ClaudeToolDef(
    name: 'gorev_yaz',
    description: 'your own recurring task, when something about them is worth learning regularly. With soru the phone asks it on those days; without soru it is work for you. durum closes it, yapildi marks today done',
    inputSchema: _obj({
      'id': _str,
      'baslik': _str,
      'soru': _str,
      'an': _e([for (final a in GorevAni.values) a.anahtar]),
      'gunler': _l(_i(1, 7)),
      'bitis': _gun,
      'durum': _e([for (final d in GorevDurumu.values) d.anahtar]),
      'yapildi': _bool,
    }),
  ),
];

Map<String, Object?> _b(String d) => {'type': 'boolean', 'description': d};

/// Eski sürümlerin araçları: yarım kalmış bir turda gelirse çalışsın diye tanınır; koça söylenmez.
final List<ClaudeToolDef> _eskiler = [
  ClaudeToolDef(
    name: 'takvim_ekle',
    description: 'one calendar item',
    inputSchema: _obj({
      'tur': _e(_takvimTurleri),
      'baslik': _str,
      'gunler': _l(_i(1, 7), min: 1),
      'baslangic': _saat,
      'bitis': _saat,
      'yer': _str,
      'kaynak': _e(['ogrenci_soyledi', 'fotograf']),
    }, ['tur', 'baslik', 'gunler', 'baslangic', 'bitis', 'kaynak']),
  ),
  ClaudeToolDef(
    name: 'anlasma_yaz',
    description: 'offer a deal you both agreed on (metin in their words, one sentence); it counts once they shake the phone. With id: the deal is over',
    inputSchema: _obj({'metin': _str, 'bitis': _gun, 'id': _str}),
  ),
];

/// Tanınan bütün araçlar ve kayıtlar (girdi denetimi için).
final List<ClaudeToolDef> kocAracTanimlari = [...kocOkumaAraclari, kocWebAraci, ...kocKayitTanimlari, ..._eskiler];

ClaudeToolDef? kocKayitTanimi(String ad) {
  for (final t in [...kocKayitTanimlari, ..._eskiler]) {
    if (t.name == ad) return t;
  }
  return null;
}

/// Öğrenciye söylenmeyen kayıt mı.
bool sessizKayitMi(String ad) => kocKayitTanimi(ad)?.description.startsWith('SILENT') ?? false;

String _tip(Map<String, Object?> s) {
  final d = s['description'];
  if (d == 'DATE' || d == 'DATETIME' || d == 'HH:MM') return '$d';
  final ek = d == null ? '' : ' ($d)';
  if (s['enum'] case final List l) return '${l.join('|')}$ek';
  return switch (s['type']) {
    'array' => '[${s['minItems'] == 4 && s['maxItems'] == 4 ? '4 int' : _tip((s['items'] as Map).cast<String, Object?>())}]$ek',
    'object' => s['properties'] == null ? '$d' : _alanlar(s),
    'integer' => '${s['maximum'] != null && s['minimum'] != null ? '${s['minimum']}-${s['maximum']}' : 'int'}$ek',
    'boolean' => 'bool$ek',
    _ => ek.trim(),
  };
}

String _alanlar(Map<String, Object?> s) {
  final gerekli = (s['required'] as List).toSet();
  return '{${[
    for (final e in (s['properties'] as Map).entries)
      () {
        final t = _tip((e.value as Map).cast<String, Object?>());
        return '${e.key}${gerekli.contains(e.key) ? '*' : ''}${t.isEmpty ? '' : ':$t'}';
      }(),
  ].join(', ')}}';
}

/// Adı verilen kayıtların kısa sözdizimi: kurallara girer. Şemadan ÜRETİLİR ki ikisi ayrışmasın.
String kayitSozdizimiSec(Set<String> adlar) => [
      for (final t in kocKayitTanimlari)
        if (adlar.contains(t.name)) '- ${t.name} ${_alanlar(t.inputSchema)}: ${t.description}',
    ].join('\n');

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
