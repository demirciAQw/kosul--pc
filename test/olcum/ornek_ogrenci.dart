/// Token ölçümü için uydurma ama gerçekçi dolulukta bir öğrenci (gerçek kişi, okul, öğretmen değil).
library;

import 'package:drift/drift.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/features/ekran/data/ekran_suresi_deposu.dart';
import 'package:kocum/features/ekran/domain/ekran_suresi.dart';
import 'package:kocum/features/koc/data/koc_bilgi_deposu.dart';
import 'package:kocum/features/koc/data/koc_cizelge_deposu.dart';
import 'package:kocum/features/koc/data/koc_hakkimda_deposu.dart';
import 'package:kocum/features/koc/data/koc_kanal_deposu.dart';
import 'package:kocum/features/koc/data/koc_sohbet_deposu.dart';
import 'package:kocum/features/koc/domain/koc_bilgi.dart';
import 'package:kocum/features/koc/domain/koc_cizelge.dart';
import 'package:kocum/features/koc/domain/koc_hedef.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/library/domain/library.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/takvim/domain/takvim.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';
import 'package:kocum/features/yapilacaklar/domain/yapilacak.dart';

/// Ölçümün "şimdi"si: salı akşamı, etüt arası.
final olcumSimdi = DateTime(2026, 12, 22, 19, 30);

int _sn(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

const _sohbet = [
  ('Selam, okuldan yeni geldim biraz yorgunum', 'Hoş geldin. Yarım saat dinlen, sonra 18:30 etüdüne kadar dünkü türev testinin kalan 12 sorusunu bitirebilirsin. Bugün okulda neler vardı?'),
  ('fizikte itme momentum işledik kimyada da çözünürlük devam', 'İtme momentum Aralık denemesinde 4 sorudan 3\'ünü yanlış yaptığın yer, tam zamanında gelmiş. Not aldıysan fotoğrafını atar mısın?'),
  ('yarın atarım defter çantada', 'Tamam, yarın bakarız. Şimdi türeve geç, 20 dakikada kaç soru çıkacak görelim.'),
  ('12 sorudan 8 doğru 3 yanlış 1 boş', 'Geçen haftaki 12\'de 6\'dan iyi. Yanlış üç sorunun fotoğrafını at, ortak bir şey var mı bakalım.'),
  ('ikisi işlem hatası biri konuyu bilmiyodum', 'Hangi konu, artan azalan mı yoksa teğet denklemi mi? İşlem hatası olan ikisinde nerede kaydın sence?'),
  ('teğet denklemi. eksiyi unutmuşum hep', 'Eksi işareti Kasım\'da da iki kez çıkmıştı. Her adımdan sonra işareti kontrol etmeyi bir hafta dene, sonra sayısına bakalım. Teğet için yarın 25 dakikalık bir konu tekrarı koyalım mı?'),
  ('olur. bu arada 5 dk telefona bakıcam', 'Bak, ama 18:30\'da etüt başlıyor. O zamana kadar 15 dakikan var.'),
  ('tamam başlıyorum', 'Hadi kolay gelsin.'),
  ('ya ben edebiyatı hiç anlamıyorum bırakıcam galiba', 'Son üç denemede edebiyat 14, 15, 15 net. Hiç anlamayan biri bunu yapamaz ama ilerlemediği de doğru. Takıldığın yer dönemler mi, şiir bilgisi mi?'),
  ('dönemler. isimler birbirine giriyo', 'O zaman her gün etütten önce 10 dakika tek dönem: üç isim, üç eser. Bugün Servetifünun ile başla, akşam üçünü bana sorusuz yaz.'),
  ('tevfik fikret cenap halit ziya', 'Üçü de doğru. Eserleri de birer tane ekle, yarın Fecriati\'ye geçeriz.'),
  ('rübabı şikeste, hac yolunda, mai ve siyah', 'Güzel, üçü de yerinde. Bu akşam başka edebiyat yok, fiziğe geç.'),
  ('bugün 3 saat çalıştım', 'Kayıtta bugün 1 saat 35 dakika görünüyor, bir de 40 dakika Instagram var. Uygulama dışında çalıştığın bir bölüm oldu mu?'),
];

Future<void> ornekOgrenciKur(AppDatabase db) async {
  DateTime saat() => olcumSimdi;
  final gun = DateTime(olcumSimdi.year, olcumSimdi.month, olcumSimdi.day);

  final hak = KocHakkimdaDeposu(db, clock: saat);
  for (final m in ['12. sınıf, sayısal', 'Yurtta kalıyor, akşam etüdü zorunlu', 'Hedefi elektrik-elektronik mühendisliği', 'Sabahları zor uyanıyor, en verimli saati 20:00-22:00', 'Pazar akşamları ailesiyle konuşuyor', 'Badminton antrenmanı haftada iki gün']) {
    await hak.ekle(m, kaynak: 'koc');
  }
  await KocHedefDeposu(db).yaz(const KocHedef(hedef: 'Elektrik-Elektronik Mühendisliği', tytNet: 95, aytNet: 65, yakinHedef: 'Şubat denemesi', yakinTytNet: 80, yakinAytNet: 48));

  final takvim = TakvimDeposu(db, clock: saat);
  const dersler = ['Matematik', 'Fizik', 'Kimya', 'Biyoloji', 'Edebiyat', 'Geometri', 'Tarih', 'İngilizce'];
  for (var i = 0; i < 24; i++) {
    final bas = 8 * 60 + 30 + (i % 8) * 50;
    await takvim.ekle(tur: TakvimTuru.ders, baslik: dersler[(i * 3) % 8], gunler: gunMaskesi([1 + i % 5]), baslangicDk: bas, bitisDk: bas + 40, kaynak: 'foto');
  }
  await takvim.ekle(tur: TakvimTuru.etut, baslik: 'Akşam etüdü 1', gunler: gunMaskesi([1, 2, 3, 4, 7]), baslangicDk: 18 * 60 + 30, bitisDk: 19 * 60 + 20);
  await takvim.ekle(tur: TakvimTuru.etut, baslik: 'Akşam etüdü 2', gunler: gunMaskesi([1, 2, 3, 4, 7]), baslangicDk: 19 * 60 + 40, bitisDk: 20 * 60 + 40);
  await takvim.ekle(tur: TakvimTuru.yemek, baslik: 'Akşam yemeği', gunler: gunMaskesi([1, 2, 3, 4, 5, 6, 7]), baslangicDk: 17 * 60 + 30, bitisDk: 18 * 60);
  await takvim.ekle(tur: TakvimTuru.uyku, baslik: 'Uyku', gunler: gunMaskesi([1, 2, 3, 4, 5, 6, 7]), baslangicDk: 23 * 60 + 30, bitisDk: 6 * 60 + 45);
  await takvim.ekle(tur: TakvimTuru.yer, baslik: 'Badminton', gunler: gunMaskesi([3, 6]), baslangicDk: 16 * 60, bitisDk: 17 * 60 + 15, yer: 'Spor salonu');

  final kitaplik = DriftLibraryRepository(db);
  for (final (i, (ad, sinav, ders)) in const [
    ('345 TYT Matematik Soru Bankası', 'TYT', 'Matematik'),
    ('AYT Matematik Soru Bankası', 'AYT', 'Matematik'),
    ('TYT Fizik Soru Bankası', 'TYT', 'Fizik'),
    ('AYT Fizik Konu Anlatımlı', 'AYT', 'Fizik'),
    ('AYT Kimya Soru Bankası', 'AYT', 'Kimya'),
    ('TYT Türkçe Paragraf', 'TYT', 'Türkçe'),
    ('AYT Edebiyat Defteri', 'AYT', 'Edebiyat'),
    ('Geometri Soru Bankası', 'TYT', 'Geometri'),
  ].indexed) {
    await kitaplik.save(Book(id: '019b4f3a-7c21-7d1e-9a4b-0000000000${i + 10}', title: ad, examType: sinav, subject: ders, pageCount: 300 + i * 8, avgQuestionsPerPage: 5, createdAt: gun));
  }

  final isler = YapilacakDeposu(db, clock: saat);
  for (final (b, t, d, g) in const [
    ('Kimya çözünürlük 30 soru', YapilacakTuru.odev, 'AYT Kimya', 1),
    ('Fizik itme momentum föyü', YapilacakTuru.odev, 'AYT Fizik', 3),
    ('Edebiyat performans ödevi', YapilacakTuru.odev, 'AYT Edebiyat', 9),
    ('Deneme analizi: Aralık TYT', YapilacakTuru.gorev, 'TYT Matematik', 2),
    ('Paragraf kitabı 40 sayfa', YapilacakTuru.odev, 'TYT Türkçe', 6),
    ('Defter notlarını temize çek', YapilacakTuru.gorev, 'AYT Fizik', 5),
  ]) {
    await isler.ekle(baslik: b, tur: t, ders: d, sonTarih: gun.add(Duration(days: g)), kaynak: 'koc');
  }

  final bilgi = KocBilgiDeposu(db, clock: saat);
  for (final (tur, k, a, v) in const [
    (BilgiTuru.okul, 'Okul', 'ders sayısı', 'günde 8 ders'),
    (BilgiTuru.okul, 'Okul', 'öğle arası', '12:20-13:10'),
    (BilgiTuru.okul, 'Yurt', 'telefon kuralı', 'etütte telefon toplanıyor, 21:00\'de veriliyor'),
    (BilgiTuru.ogretmen, 'Fizik öğretmeni', 'sınav tipi', 'klasik, 5 soru'),
    (BilgiTuru.ogretmen, 'Fizik öğretmeni', 'işleyiş', 'konu anlatımından sonra föy dağıtıyor'),
    (BilgiTuru.ogretmen, 'Matematik öğretmeni', 'ödev düzeni', 'her cuma 40 soru'),
    (BilgiTuru.ogretmen, 'Kimya öğretmeni', 'sınav tipi', 'yarısı test yarısı klasik'),
    (BilgiTuru.ogretmen, 'Edebiyat öğretmeni', 'beklenti', 'eser özetlerini kendi cümleleriyle istiyor'),
    (BilgiTuru.sinav, 'Matematik 2. yazılı', 'tarih', '6 Ocak 2027'),
    (BilgiTuru.sinav, 'Fizik 2. yazılı', 'tarih', '8 Ocak 2027'),
    (BilgiTuru.sinav, 'Kurum denemesi', 'sıklık', 'iki haftada bir cumartesi'),
    (BilgiTuru.duzen, 'Sabah', 'kalkış', '06:45, servise 07:30\'da biniyor'),
    (BilgiTuru.duzen, 'Akşam', 'serbest zaman', '21:00-22:30 arası'),
    (BilgiTuru.calisma, 'Matematik', 'yöntem', 'önce video sonra test'),
    (BilgiTuru.calisma, 'Edebiyat', 'yöntem', 'her gün tek dönem, üç isim üç eser'),
    (BilgiTuru.calisma, 'Yanlışlar', 'sık hata', 'eksi işareti unutma'),
    (BilgiTuru.ders, 'AYT Matematik', 'okulda konu', 'türev uygulamaları'),
    (BilgiTuru.ders, 'AYT Kimya', 'okulda konu', 'çözünürlük dengesi'),
  ]) {
    await bilgi.ekle(tur: tur, konu: k, alan: a, deger: v, kaynak: BilgiKaynagi.ogrenciDedi);
  }

  final cizelge = KocCizelgeDeposu(db, clock: saat);
  Future<void> blok(int g, int s1, int d1, int s2, int d2, CizelgeTuru t, String a, [String? ders]) =>
      cizelge.cizelgeEkle(baslangic: gun.add(Duration(days: g, hours: s1, minutes: d1)), bitis: gun.add(Duration(days: g, hours: s2, minutes: d2)), tur: t, aciklama: a, ders: ders, kaynak: CizelgeKaynagi.ogrenciDedi).then((_) {});
  await blok(-1, 21, 0, 22, 30, CizelgeTuru.serbest, 'yurtta arkadaşlarla');
  await blok(-1, 23, 50, 30, 45, CizelgeTuru.uyku, 'geç yattı, telefonla');
  await blok(0, 8, 30, 15, 10, CizelgeTuru.ders, 'okul, 8 ders');
  await blok(0, 15, 40, 16, 20, CizelgeTuru.calisma, 'türev testi 12 soru', 'AYT Matematik');
  await blok(0, 17, 30, 18, 0, CizelgeTuru.yemek, 'akşam yemeği');
  await blok(0, 18, 30, 19, 20, CizelgeTuru.etut, 'fizik föyü', 'AYT Fizik');
  for (final (g, d, k) in const [
    (1, 'AYT Fizik', 'İtme ve momentum'), (1, 'AYT Kimya', 'Çözünürlük dengesi'), (2, 'AYT Matematik', 'Türevde teğet denklemi'),
    (4, 'AYT Biyoloji', 'Bitkisel hormonlar'), (5, 'AYT Matematik', 'Artan azalan fonksiyon'), (6, 'AYT Edebiyat', 'Servetifünun şiiri'),
    (8, 'AYT Fizik', 'Enerji korunumu'), (9, 'AYT Kimya', 'Asit baz dengesi'), (12, 'TYT Tarih', 'Tanzimat dönemi'), (14, 'TYT Geometri', 'Çemberde açı'),
  ]) {
    await cizelge.okulEkle(tarih: gun.subtract(Duration(days: g)), ders: d, konu: k, notAldi: g.isEven);
  }
  await cizelge.takipEkle(soru: 'Fizik defterinin fotoğrafını getirdi mi?', sorulacak: olcumSimdi.subtract(const Duration(hours: 1)), neden: 'itme momentum notu');
  await cizelge.takipEkle(soru: 'Türev yanlışlarının fotoğrafı', sorulacak: olcumSimdi.add(const Duration(hours: 2)));

  final ekran = EkranSuresiDeposu(db);
  const uyg = ['Instagram', 'YouTube', 'WhatsApp', 'Chrome', 'Spotify', 'Telegram', 'Galeri', 'Kamera', 'Hesap Makinesi', 'Haritalar'];
  for (var g = 0; g < 7; g++) {
    final b = gun.subtract(Duration(days: g));
    await ekran.kaydet(OlcumAraligi(bas: b, bit: g == 0 ? olcumSimdi : b.add(const Duration(days: 1)), baglam: 'gun', etiket: 'Gün'),
        [for (final (i, u) in uyg.indexed) UygulamaSuresi(ad: u, dk: (70 - i * 7 + g * 3) ~/ (i + 1) + 2)]);
  }
  for (final (b, d) in const [(18, 30), (15, 40)]) {
    final bas = gun.add(Duration(hours: b, minutes: d));
    await ekran.kaydet(OlcumAraligi(bas: bas, bit: bas.add(const Duration(minutes: 45)), baglam: b == 18 ? 'etut' : 'oturum', etiket: 'x'), const [UygulamaSuresi(ad: 'Instagram', dk: 9), UygulamaSuresi(ad: 'WhatsApp', dk: 3)]);
  }

  // 26 oturum, 90 soru kartı, 5 deneme: özet dolu olsun.
  for (var i = 0; i < 26; i++) {
    final bas = gun.subtract(Duration(days: i)).add(Duration(hours: 15 + i % 5, minutes: 40));
    await db.customInsert("INSERT INTO study_sessions (id, status, started_at, ended_at) VALUES (?, 'completed', ?, ?)",
        variables: [Variable.withString('oturum-$i'), Variable.withInt(_sn(bas)), Variable.withInt(_sn(bas.add(Duration(minutes: 40 + i % 4 * 10))))]);
    await db.customInsert("INSERT INTO session_items (id, session_id, label, pages, sort_order, subject) VALUES (?, ?, ?, '[]', 0, ?)",
        variables: [Variable.withString('oge-$i'), Variable.withString('oturum-$i'), Variable.withString('AYT Mat › Türev testi'), Variable.withString('AYT Matematik')]);
  }
  const konular = [('AYT Matematik', 'Türev'), ('AYT Fizik', 'İtme ve momentum'), ('AYT Kimya', 'Çözünürlük'), ('TYT Türkçe', 'Paragraf'), ('TYT Geometri', 'Çember'), ('AYT Edebiyat', 'Dönemler')];
  for (var i = 0; i < 90; i++) {
    final (d, k) = konular[i % 6];
    await db.customInsert(
        "INSERT INTO question_cards (id, status, origin, source_name, subject, topic_text, reason, difficulty, search_text, created_at) VALUES (?, ?, 'independent', 'Test', ?, ?, ?, 3, '', ?)",
        variables: [
          Variable.withString('kart-$i'), Variable.withString(i % 3 == 0 ? 'correct' : 'wrong'), Variable.withString(d), Variable.withString(k),
          i % 3 == 0 ? const Variable<String>(null) : Variable.withString(['calculation', 'knowledgeGap', 'carelessness'][i % 3]), Variable.withInt(_sn(gun.subtract(Duration(days: i ~/ 3)))),
        ]);
  }

  // Son üç günün sohbeti: 39 turluk, gerçekçi uzunlukta.
  final sohbet = KocSohbetDeposu(db, clock: saat);
  var z = olcumSimdi.subtract(const Duration(hours: 60));
  for (var tur = 0; tur < 3; tur++) {
    for (final (o, k) in _sohbet) {
      await sohbet.ekle(rol: 'ogrenci', metin: o, zaman: z);
      await sohbet.ekle(rol: 'koc', metin: k, kaynak: 'claude', zaman: z.add(const Duration(minutes: 1)));
      z = z.add(const Duration(minutes: 7));
    }
    z = z.add(const Duration(hours: 17));
  }
}
