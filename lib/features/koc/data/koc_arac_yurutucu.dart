import 'dart:convert';

import 'package:drift/drift.dart' show Value, Variable;

import '../../../core/database/app_database.dart';
import '../../../core/ledger/ledger_service.dart';
import '../../../core/utils/id_generator.dart';
import '../../anlik/domain/anlik.dart';
import '../../anlik/domain/anlik_repository.dart';
import '../../library/domain/library.dart';
import '../../study_session/domain/study_session.dart';
import '../../takvim/data/takvim_deposu.dart';
import '../../takvim/domain/takvim.dart';
import '../../yapilacaklar/data/yapilacak_deposu.dart';
import '../../yapilacaklar/domain/yapilacak.dart';
import '../domain/koc_ara.dart';
import '../domain/coach_model.dart';
import '../domain/koc_arac_tanimlari.dart';
import 'koc_araclari.dart';
import 'koc_gizli_deposu.dart';

/// Koçun hazırladığı oturum: Ahmet BAŞLA'ya basınca başlar.
class HazirOturum {
  const HazirOturum(this.bolumler);
  final List<SessionItemDraft> bolumler;
}

/// Araçları çalıştırır. Yazan araçlar `LedgerService.withSource('claude', session: oturum)`
/// içinde çalışır: değişiklik defterine koç adıyla geçer, oturumca ya da tek tek geri alınır.
/// Koç SİLMEZ. Koçtan gizlenen kayda dokunmaz.
class KocAracYurutucu {
  KocAracYurutucu({
    required AppDatabase db,
    required this.araclar,
    required this.takvim,
    required this.yapilacak,
    required this.kutuphane,
    required this.anlik,
    required this.gizli,
    DateTime Function()? clock,
    IdGenerator ids = const UuidV7Generator(),
  })  : _db = db,
        _ledger = LedgerService(db),
        _clock = clock ?? DateTime.now,
        _ids = ids;

  final AppDatabase _db;
  final LedgerService _ledger;
  final KocAraclari araclar;
  final TakvimDeposu takvim;
  final YapilacakDeposu yapilacak;
  final LibraryRepository kutuphane;
  final AnlikRepository anlik;
  final KocGizliDeposu gizli;
  final DateTime Function() _clock;
  final IdGenerator _ids;

  /// Son `oturum_hazirla` çağrısı (yoksa null). Denetleyici okuyup sıfırlar.
  HazirOturum? hazirOturum;

  static const yazanAraclar = {
    'kitap_ekle',
    'yapilacak_ekle',
    'yapilacak_guncelle',
    'takvim_ekle',
    'takvim_guncelle',
    'etiket_ekle',
    'silme_oner',
  };

  Future<KocAracCevabi> calistir(String ad, Map<String, Object?> girdi, {required String oturum}) async {
    try {
      if (yazanAraclar.contains(ad)) {
        return await _ledger.withSource('claude', session: oturum, body: () => _yaz(ad, girdi, oturum));
      }
      return await _oku(ad, girdi);
    } on ArgumentError catch (e) {
      return KocAracCevabi('Geçersiz girdi: ${e.message}', hata: true);
    } on FormatException catch (e) {
      return KocAracCevabi('Geçersiz girdi: ${e.message}', hata: true);
    }
  }

  static String _s(Map<String, Object?> g, String k, {bool zorunlu = false}) {
    final v = g[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (zorunlu) throw ArgumentError('"$k" gerekli.');
    return '';
  }

  static String? _sOrNull(Map<String, Object?> g, String k) {
    final v = _s(g, k);
    return v.isEmpty ? null : v;
  }

  static List<int> _gunler(Object? v) => [
        if (v is List)
          for (final x in v)
            if (x is num && x >= 1 && x <= 7) x.toInt(),
      ];

  Future<KocAracCevabi> _oku(String ad, Map<String, Object?> g) async {
    switch (ad) {
      case 'veri_ara':
        final turler = {
          for (final t in (g['turler'] is List ? g['turler'] as List : const []))
            for (final a in AraTur.values)
              if (a.anahtar == t) a,
        };
        final sonuc = await araclar.ara(_s(g, 'sorgu', zorunlu: true), turler: turler.isEmpty ? null : turler, sinir: 20);
        return KocAracCevabi(sonuc.isEmpty ? 'Sonuç yok.' : jsonEncode([for (final p in sonuc) p.toJson()]));
      case 'oturum_hazirla':
        final bolumler = <SessionItemDraft>[];
        for (final b in (g['bolumler'] is List ? g['bolumler'] as List : const [])) {
          if (b is! Map) continue;
          final m = Map<String, Object?>.from(b);
          final baslik = _s(m, 'baslik', zorunlu: true);
          final kitapId = _sOrNull(m, 'kitap_id');
          Book? kitap;
          if (kitapId != null) {
            kitap = await kutuphane.findById(kitapId);
            if (kitap == null) return KocAracCevabi('Kitap bulunamadı: $kitapId. Önce kitap_ekle.', hata: true);
          }
          final etkinlik = switch (_s(m, 'etkinlik')) {
            'konu' => StudyActivity.lecture,
            'video' => StudyActivity.video,
            'tekrar' => StudyActivity.review,
            'diger' => StudyActivity.other,
            'soru' => kitap == null ? StudyActivity.questions : null,
            _ => kitap == null ? StudyActivity.lecture : null,
          };
          bolumler.add(SessionItemDraft(
            label: baslik,
            pages: const [],
            bookId: kitap?.id,
            subject: _sOrNull(m, 'ders') ?? (kitap == null ? null : '${kitap.examType} ${kitap.subject}'),
            activity: etkinlik,
          ));
        }
        if (bolumler.isEmpty) return const KocAracCevabi('En az bir bölüm gerekli.', hata: true);
        hazirOturum = HazirOturum(bolumler);
        return KocAracCevabi('Oturum hazır (${bolumler.length} bölüm). Ahmet ekranda BAŞLA\'ya basınca başlar; '
            'sen başlatma ve başladı deme.');
    }
    return KocAracCevabi('Bilinmeyen araç: $ad', hata: true);
  }

  Future<KocAracCevabi> _yaz(String ad, Map<String, Object?> g, String oturum) async {
    switch (ad) {
      case 'kitap_ekle':
        final baslik = _s(g, 'baslik', zorunlu: true);
        final sinav = _s(g, 'sinav', zorunlu: true).toUpperCase();
        if (!{'TYT', 'AYT', 'YDT'}.contains(sinav)) throw ArgumentError('sinav TYT, AYT ya da YDT olmalı.');
        final ders = _s(g, 'ders', zorunlu: true);
        final id = _ids.next();
        await kutuphane.save(Book(
          id: id,
          title: baslik,
          publisher: _sOrNull(g, 'yayinevi'),
          examType: sinav,
          subject: ders,
          pageCount: 0,
          avgQuestionsPerPage: 0,
          createdAt: _clock(),
        ));
        final yid = await yapilacak.ekle(
          baslik: '"$baslik" kitabının bilgilerini doldur (sayfa sayısı, konular)',
          tur: YapilacakTuru.eksikBilgi,
          ders: '$sinav $ders',
          kaynak: 'koc',
          bagliTablo: 'books',
          bagliId: id,
        );
        return KocAracCevabi('Kitap eklendi (kimlik $id), bilgisi eksik. Doldurma görevi: $yid. '
            'Boş saatinde ya da yurtta Ahmet\'e hatırlat.', ozet: 'Kitap ekledim: $baslik (bilgisi eksik)');
      case 'yapilacak_ekle':
        final baslik = _s(g, 'baslik', zorunlu: true);
        final son = _sOrNull(g, 'son_tarih');
        final hat = _sOrNull(g, 'hatirlat');
        final sonTarih = tarihCoz(son);
        final hatirlat = zamanCoz(hat);
        if (son != null && sonTarih == null) throw ArgumentError('son_tarih YYYY-AA-GG olmalı.');
        if (hat != null && hatirlat == null) throw ArgumentError('hatirlat YYYY-AA-GGTSS:DD olmalı.');
        final id = await yapilacak.ekle(
          baslik: baslik,
          tur: YapilacakTuru.coz(_s(g, 'tur')),
          ders: _sOrNull(g, 'ders'),
          sonTarih: sonTarih,
          hatirlat: hatirlat,
          kaynak: 'koc',
          notMetni: _sOrNull(g, 'not'),
        );
        return KocAracCevabi('Eklendi: $id', ozet: 'Yapılacaklara ekledim: $baslik');
      case 'yapilacak_guncelle':
        final id = _s(g, 'id', zorunlu: true);
        final eski = await yapilacak.bul(id);
        if (eski == null) return KocAracCevabi('Yapılacak bulunamadı: $id', hata: true);
        DateTime? Function()? tarihAlani(String k, DateTime? Function(String?) coz) {
          final v = _sOrNull(g, k);
          if (v == null) return null;
          if (v == 'yok') return () => null;
          final d = coz(v);
          if (d == null) throw ArgumentError('$k biçimi geçersiz.');
          return () => d;
        }

        final durum = _sOrNull(g, 'durum');
        await yapilacak.guncelle(
          id,
          baslik: _sOrNull(g, 'baslik'),
          durum: durum == null ? null : YapilacakDurumu.coz(durum),
          sonTarih: tarihAlani('son_tarih', tarihCoz),
          hatirlat: tarihAlani('hatirlat', zamanCoz),
        );
        return KocAracCevabi('Güncellendi: $id', ozet: durum == 'bitti' ? 'Bitti işaretledim: ${eski.baslik}' : 'Güncelledim: ${eski.baslik}');
      case 'takvim_ekle':
        final bas = saatCoz(_s(g, 'baslangic', zorunlu: true));
        final bit = saatCoz(_s(g, 'bitis', zorunlu: true));
        if (bas == null || bit == null) throw ArgumentError('Saat SS:DD olmalı.');
        final gunler = _gunler(g['gunler']);
        if (gunler.isEmpty) throw ArgumentError('En az bir gün gerekli.');
        final baslik = _s(g, 'baslik', zorunlu: true);
        final tur = TakvimTuru.coz(_s(g, 'tur'));
        final id = await takvim.ekle(
          tur: tur,
          baslik: baslik,
          gunler: gunMaskesi(gunler),
          baslangicDk: bas,
          bitisDk: bit,
          yer: _sOrNull(g, 'yer'),
          kaynak: _s(g, 'kaynak') == 'fotograf' ? 'foto' : 'koc',
        );
        return KocAracCevabi('Eklendi: $id',
            ozet: 'Takvime ekledim: ${tur.ad} · $baslik, ${gunlerMetni(gunMaskesi(gunler))} ${saatMetni(bas)}–${saatMetni(bit)}');
      case 'takvim_guncelle':
        final id = _s(g, 'id', zorunlu: true);
        final eski = await takvim.bul(id);
        if (eski == null) return KocAracCevabi('Takvim kalemi bulunamadı: $id', hata: true);
        final basM = _sOrNull(g, 'baslangic');
        final bitM = _sOrNull(g, 'bitis');
        final bas = basM == null ? null : saatCoz(basM);
        final bit = bitM == null ? null : saatCoz(bitM);
        if ((basM != null && bas == null) || (bitM != null && bit == null)) throw ArgumentError('Saat SS:DD olmalı.');
        final gunler = _gunler(g['gunler']);
        final yer = _sOrNull(g, 'yer');
        final tur = _sOrNull(g, 'tur');
        await takvim.guncelle(
          id,
          tur: tur == null ? null : TakvimTuru.coz(tur),
          baslik: _sOrNull(g, 'baslik'),
          gunler: gunler.isEmpty ? null : gunMaskesi(gunler),
          baslangicDk: bas,
          bitisDk: bit,
          yer: yer == null ? null : () => yer,
        );
        return KocAracCevabi('Güncellendi: $id', ozet: 'Takvimde değiştirdim: ${eski.baslik}');
      case 'etiket_ekle':
        final tablo = _s(g, 'tablo', zorunlu: true);
        final id = _s(g, 'id', zorunlu: true);
        if (tablo != 'anlik_notes' && tablo != 'question_cards') throw ArgumentError('tablo geçersiz.');
        if ((await gizli.hepsi()).gizliMi(tablo, id)) return const KocAracCevabi('Bu kayıt koçtan gizli.', hata: true);
        final satir = await _db.customSelect('SELECT 1 FROM $tablo WHERE id = ?', variables: [Variable<String>(id)]).get();
        if (satir.isEmpty) return KocAracCevabi('Kayıt bulunamadı: $id', hata: true);
        final etiketler = [
          for (final e in (g['etiketler'] is List ? g['etiketler'] as List : const []))
            if (e is String && e.trim().isNotEmpty) e.trim(),
        ];
        if (etiketler.isEmpty) throw ArgumentError('En az bir etiket gerekli.');
        final mevcut = {for (final t in await anlik.allTags()) t.name: t};
        for (final etiket in etiketler) {
          var t = mevcut[tagKey(etiket)];
          if (t == null) {
            t = Tag(id: _ids.next(), name: tagKey(etiket), label: etiket, createdAt: _clock(), source: Source.claude);
            await anlik.saveTag(t);
            mevcut[t.name] = t;
          }
          if (tablo == 'anlik_notes') {
            await anlik.addNoteTag(id, t.id, source: Source.claude);
          } else {
            await anlik.addCardTag(id, t.id, source: Source.claude);
          }
        }
        return KocAracCevabi('Etiketlendi.', ozet: 'Etiketledim: ${etiketler.join(', ')}');
      case 'silme_oner':
        final tablo = _s(g, 'tablo', zorunlu: true);
        final id = _s(g, 'id', zorunlu: true);
        await _db.into(_db.silmeOnerileri).insert(SilmeOnerileriCompanion.insert(
              id: _ids.next(),
              tablo: tablo,
              satirId: id,
              neden: Value(_s(g, 'neden')),
              oneren: const Value('claude'),
              oturumId: Value(oturum),
              createdAt: _clock(),
            ));
        return const KocAracCevabi('Silme önerisi Ahmet\'in onayına sunuldu; silinmedi.', ozet: 'Silmeyi önerdim (onayını bekliyor)');
    }
    return KocAracCevabi('Bilinmeyen araç: $ad', hata: true);
  }
}
