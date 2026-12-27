import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/notifications/notifications_init.dart';
import '../takvim/domain/takvim.dart';
import 'domain/koc_mesaj_ayarlari.dart';
import 'domain/koc_mesaj_kurallari.dart';
import 'data/koc_bildirim_deposu.dart';
import 'data/koc_mesaj_girdi_okuyucu.dart';
import 'data/koc_sohbet_deposu.dart';

/// (Flutter eklentisi kullandığı için `data/` dışında: `data` saf Dart kalır, hijyen testi denetler.)
///
/// Koç mesajlarını yerel bildirim olarak planlar (arka plan işi YOK: uygulama açılınca ve veri
/// değişince yeniden planlanır). Metinler şablonla yerelde üretilir; LLM çağrısı yok.
///
/// Zamanlama `inexactAllowWhileIdle` (tam alarm izni istenmez; birkaç dakika kayabilir).
/// Bildirim numaraları [ilkNo]..[ilkNo]+9; yeniden planlamada önce hepsi iptal edilir.
/// Yatma hatırlatması AYRI, sessiz kanalda (`kocum_koc_yatma`, düşük önem): ses/titreşim yok,
/// ekranı açtırmaz; öbür mesajlar `kocum_koc` kanalında.
// ignore: prefer_initializing_formals
class KocBildirimServisi {
  KocBildirimServisi({
    FlutterLocalNotificationsPlugin? plugin,
    required KocBildirimDeposu bildirimler,
    required KocMesajGirdiOkuyucu girdiOkuyucu,
    required KocSohbetDeposu sohbet,
    required Future<KocMesajAyarlari> Function() ayarOku,
    DateTime Function()? clock,
    Future<List<TakvimKalemi>> Function()? takvimOku,
    Future<Map<String, String>> Function()? cesitOku,
  })  : _takvimOku = takvimOku,
        _cesitOku = cesitOku,
        _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _bildirimler = bildirimler,
        _girdi = girdiOkuyucu,
        _sohbet = sohbet,
        _ayarOku = ayarOku,
        _clock = clock ?? DateTime.now;

  final FlutterLocalNotificationsPlugin _plugin;
  final KocBildirimDeposu _bildirimler;
  final KocMesajGirdiOkuyucu _girdi;
  final KocSohbetDeposu _sohbet;
  final Future<KocMesajAyarlari> Function() _ayarOku;
  final DateTime Function() _clock;

  /// Haftalık takvim: ders, etüt, uyku ve yemek saatlerine mesaj düşmez (yatma mesajı hariç).
  final Future<List<TakvimKalemi>> Function()? _takvimOku;

  /// Haiku'nun yeniden yazdığı metinler (şablon metni → çeşit). Yoksa şablon gider.
  final Future<Map<String, String>> Function()? _cesitOku;

  Future<List<PlanlananMesaj>> _takvimeUydur(List<PlanlananMesaj> plan) async {
    final takvim = await _takvimOku?.call() ?? const <TakvimKalemi>[];
    final cesit = await _cesitOku?.call() ?? const <String, String>{};
    final sonuc = <PlanlananMesaj>[];
    for (final m in plan) {
      var zaman = m.zaman;
      if (m.sablon != MesajSablonu.yatma && kocSessizMi(takvim, zaman)) {
        // Olay mesajı (okul dönüşü, oturum sonrası, takip) düşmez: sessiz blok bitince gider (en çok 2 kaydırma, aynı gün).
        if (!_olaySablonlari.contains(m.sablon)) continue;
        for (var i = 0; i < 2 && kocSessizMi(takvim, zaman); i++) {
          final bitis = _sessizBitisi(takvim, zaman);
          if (bitis == null) break;
          zaman = bitis.add(const Duration(minutes: 5));
        }
        if (kocSessizMi(takvim, zaman) || zaman.day != m.zaman.day) continue;
      }
      final metin = cesit[m.metin] ?? m.metin;
      sonuc.add(zaman == m.zaman && metin == m.metin ? m : PlanlananMesaj(zaman: zaman, sablon: m.sablon, metin: metin, neden: m.neden));
    }
    return sonuc;
  }

  static const _olaySablonlari = {MesajSablonu.okulDonusu, MesajSablonu.oturumSonrasi, MesajSablonu.takip};

  /// [t] anını kapsayan sessiz takvim kalemlerinin en geç bitişi.
  static DateTime? _sessizBitisi(List<TakvimKalemi> takvim, DateTime t) {
    DateTime? son;
    for (final k in suAnkiKalemler(takvim, t)) {
      if (!k.tur.sessiz) continue;
      final gunBasi = DateTime(t.year, t.month, t.day);
      // Gece yarısını geçen kalemde ve sabah tarafındaysak bitiş bugündür; aksi hâlde aynı gün ya da ertesi gün.
      var bitis = gunBasi.add(Duration(minutes: k.bitisDk));
      if (!bitis.isAfter(t)) bitis = bitis.add(const Duration(days: 1));
      if (son == null || bitis.isAfter(son)) son = bitis;
    }
    return son;
  }

  static const ilkNo = 5200;
  static const enCok = 10;
  static const kanal = 'kocum_koc';
  static const yatmaKanali = 'kocum_koc_yatma';
  static const yukOnEki = 'koc:';

  static const _normal = NotificationDetails(
    android: AndroidNotificationDetails(
      kanal,
      'Koç mesajları',
      channelDescription: 'Koçtan kısa, veriye dayalı mesajlar',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
  );
  static const _yatma = NotificationDetails(
    android: AndroidNotificationDetails(
      yatmaKanali,
      'Koç yatma hatırlatması',
      channelDescription: 'Yatma saatinde sessiz, tek mesaj',
      importance: Importance.low,
      priority: Priority.low,
      playSound: false,
      enableVibration: false,
    ),
  );

  Future<void> init() => initNotificationsOnce(_plugin);

  /// Bildirime dokunma akışı (uygulama açıkken): yük metni.
  Stream<String> get dokunmalar => notificationTaps;

  /// Uygulama bildirime dokunularak açıldıysa (soğuk başlangıç) yükü; yoksa null.
  Future<String?> acilisYuku() => launchPayload(_plugin);

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Bildirim izni var mı (Android 13+ çalışma zamanı izni).
  Future<bool> izinVar() async {
    await init();
    return await _android?.areNotificationsEnabled() ?? true;
  }

  /// İzni ister (Ayarlar'da mesajları açarken).
  Future<bool> izinIste() async {
    await init();
    return await _android?.requestNotificationsPermission() ?? true;
  }

  Future<void> _son = Future.value();

  /// Yeniden planlama TEK SIRADA çalışır (iç içe çağrılar birbirini ezmez); her çağrı güncel ayarı okur.
  /// Önce yalnız hâlâ bekleyen ve zamanı GELECEKTE olan koç bildirimleri iptal edilir (gösterilmiş ya da
  /// zamanı gelmiş olana dokunulmaz); ayar açık ve izin varsa önümüzdeki 48 saatin mesajları kurulur.
  /// Numaralar 5200–5209 içinde döngüsel verilir (gösterilmiş bildirimin numarası hemen yeniden kullanılmaz).
  Future<List<PlanlananMesaj>> yenidenPlanla() {
    final f = _son.then((_) => _planla());
    _son = f.then((_) {}, onError: (Object _) {});
    return f;
  }

  Future<List<PlanlananMesaj>> _planla() async {
    await init();
    final simdi = _clock();
    final kullanilan = <int>{};
    for (final r in await _plugin.pendingNotificationRequests()) {
      if (r.id < ilkNo || r.id >= ilkNo + enCok) continue;
      final id = yuktenKimlik(r.payload);
      final satir = id == null ? null : await _bildirimler.bul(id);
      if (satir == null || satir.zaman.isAfter(simdi)) {
        await _plugin.cancel(r.id);
      } else {
        kullanilan.add(r.id);
      }
    }
    await _bildirimler.planlilariGecmisiGonderildi(simdi);
    await _bildirimler.gelecekPlanlilariIptalEt();
    await _bildirimler.eskiIptalleriSil(simdi);
    final ayar = await _ayarOku();
    if (!ayar.acik || !await izinVar()) return const [];
    final plan = (await _takvimeUydur(kocMesajPlani(await _girdi.oku(simdi: simdi, ayar: ayar)))).take(enCok - kullanilan.length).toList();
    var n = await _bildirimler.sonNo() ?? (ilkNo + enCok - 1);
    for (final m in plan) {
      do {
        n = ilkNo + ((n - ilkNo + 1) % enCok);
      } while (kullanilan.contains(n));
      final id = await _bildirimler.planliEkle(no: n, mesaj: m);
      await _plugin.zonedSchedule(
        n,
        'Koç',
        m.metin,
        tz.TZDateTime.from(m.zaman, tz.UTC),
        m.sablon == MesajSablonu.yatma ? _yatma : _normal,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: '$yukOnEki$id',
      );
    }
    return plan;
  }

  /// Çeşitlendirme için şablon metinleri (çeşit uygulanmamış) ve son 7 günde gönderilenler. Bunlar
  /// Claude'a gider: sağlıktan türeyen mesaj (kısa uyku) HİÇ girmez.
  Future<({List<String> plan, List<String> gonderilen})> cesitGirdisi() async {
    final ayar = await _ayarOku();
    final plan = [for (final m in kocMesajPlani(await _girdi.oku(simdi: _clock(), ayar: ayar)).take(enCok)) if (!saglikTurevSablonlari.contains(m.sablon.anahtar)) m.metin];
    final gonderilen = [for (final b in (await _bildirimler.sonGunler(gun: 7)).reversed) if (b.durum == 'gonderildi' && !saglikTurevSablonlari.contains(b.sablon)) b.metin];
    return (plan: plan, gonderilen: gonderilen);
  }

  /// Ayarlar önizlemesi: şu an planlanacak mesajlar (kuruma yapmaz).
  Future<List<PlanlananMesaj>> onizle() async {
    final ayar = await _ayarOku();
    return (await _takvimeUydur(kocMesajPlani(await _girdi.oku(simdi: _clock(), ayar: ayar)))).take(enCok).toList();
  }

  /// Yükten bildirim kimliği: `koc:<id>` → `<id>`; başka yük null.
  static String? yuktenKimlik(String? yuk) => yuk != null && yuk.startsWith(yukOnEki) && yuk.length > yukOnEki.length ? yuk.substring(yukOnEki.length) : null;

  /// Bildirime dokunuldu: `acildi` yazılır; metin sohbete koç mesajı olarak TEK KEZ düşer (`b-<id>`).
  /// LLM isteği gitmez. Kayıt yoksa (başka cihaz/eski) hiçbir şey yapmaz.
  Future<void> dokunuldu(String id) async {
    final b = await _bildirimler.bul(id);
    if (b == null) return;
    await _bildirimler.acildiYaz(id, _clock());
    await _sohbet.ekle(rol: 'koc', metin: sabitSablonMetni(b.sablon) ?? b.metin, kaynak: 'bildirim', bildirimId: id, zaman: b.zaman, id: 'b-$id', yoksaEkle: true);
  }

  /// Öğrenci sohbete yazdı: bugünkü cevapsız koç mesajları `cevaplandi` olur (önce zamanı geçen
  /// "planli" satırlar gönderilmiş sayılır).
  Future<void> cevapIsle(DateTime simdi) async {
    await kocCevapIsle(_bildirimler, simdi);
  }
}

/// Aynı bildirim kimliği oturum içinde ikinci kez yönlendirme yapmasın (soğuk başlangıç yükü + dokunma akışı).
class KocYukSuzgeci {
  final _gorulen = <String>{};

  /// `koc:<id>` yükünden kimlik; geçersiz ya da daha önce işlenmişse null.
  String? yeniKimlik(String? yuk) {
    final id = KocBildirimServisi.yuktenKimlik(yuk);
    return id != null && _gorulen.add(id) ? id : null;
  }
}
