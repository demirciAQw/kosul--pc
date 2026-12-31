/// Telefon nöbeti ve el sıkışma için Android yaması.
///
/// Pencere türleri: `calisma`, `odev`, `ders`. `uyar` penceresinde uyarır; `engel` penceresinde öğrencinin
/// seçtiği uygulamalar ([KocumNobetServisi] `cikar`) her açılışta kapatılıp ana ekrana dönülür.
///
/// Nöbet: Dart pencereleri verir ([kanal] `kocum/nobet`, `kur`); liste cihazda saklanır. Pencere
/// başlayınca tam zamanlı alarm sessiz bir ön plan servisi başlatır. Servis yalnız ekran açık ve kilit
/// kalkıkken bakar: serbest olmayan bir uygulama öndeyse kesintisiz titreşim, 15 saniyede bir bildirim, saniyede
/// bir yanan flaş ve (izin verildiyse) tam sayfa uyarı. Telefon bırakılınca, Koçum ya da serbest bir
/// uygulama açılınca, görüşmede ve alarm çalarken susar. "10 dakika ara" ve "Bugünlük kapat" her
/// uyarıda vardır. Ağ ve yapay zekâ yok.
///
/// Servis öldürülürse 15 dakikada bir kurulan alarm onu geri getirir; telefon yeniden başlayınca
/// liste yeniden kurulur. Hangi uygulamanın açık olduğu kullanım erişimi iznine bağlıdır; izin yoksa
/// flaş ve tam sayfa çalışmaz, yalnız bildirim gelir.
///
/// El sıkışma: `salla` ivmeölçeri dinler. Sallandığı sürece telefon titrer ve her hareket Dart'a gider
/// (`hareket`: çizim onunla sallanır); toplam bir buçuk saniye sallanınca güçlü bir son titreşimle true döner.
///
/// Titreşimler ALARM niteliğiyle verilir ([KocumTitresim]): Android pil tasarrufunda dokunma ve bildirim
/// titreşimlerini keser. Telefonun titreşimi ayardan kapatılmışsa hiçbiri çalışmaz (`titresim` bunu söyler).
///
/// Flaş saniyede birden hızlı yanıp sönmez (ışığa duyarlılık). Fonksiyonlar saf ve idempotenttir;
/// test/nobet_patch_test.dart ile denenir. _patchAlarm'dan SONRA (KocumAlarmlar'ı kullanır).
library;

const nobetRegisterCall = 'flutterEngine.plugins.add(KocumNobetPlugin())';

String patchNobetMainActivity(String source) {
  if (source.contains(nobetRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$nobetRegisterCall',
  );
}

const _izinler = [
  '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>',
  '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>',
  '<uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>',
];

String patchNobetManifest(String manifest) {
  var s = manifest;
  for (final izin in _izinler) {
    final ad = RegExp(r'android\.permission\.[A-Z_]+"').firstMatch(izin)![0]!;
    if (!s.contains(ad)) s = s.replaceFirst('<application', '$izin\n    <application');
  }
  if (s.contains('KocumNobetServisi')) return s;
  return s.replaceFirst('</application>', '''
        <service android:exported="false" android:foregroundServiceType="specialUse" android:name=".KocumNobetServisi">
            <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" android:value="Ogrencinin kendi istegiyle calisma saatinde telefonu birakma uyarisi"/>
        </service>
        <receiver android:exported="false" android:name=".KocumNobetAlici">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
            </intent-filter>
        </receiver>
        <activity
            android:exported="false"
            android:name=".KocumNobetEkrani"
            android:excludeFromRecents="true"
            android:launchMode="singleInstance"
            android:taskAffinity=""
            android:theme="@android:style/Theme.DeviceDefault.NoActionBar" />
    </application>''');
}

/// Kotlin dosyası. Dart `\'\'\'` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
String nobetKotlin(String package) => '''
package $package

import android.app.Activity
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.AlarmClock
import android.provider.MediaStore
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/// Koçum: telefon nöbeti (tool/nobet_patch.dart).
object KocumNobet {
    const val KANAL = "kocum_nobet_2"

    /// 10.7.0'ın kendi titreşen kanalı: ayarı değiştirilemediği için yenisi açıldı.
    const val ESKI_KANAL = "kocum_nobet"
    const val KANAL_SESSIZ = "kocum_nobet_sessiz"
    const val KANAL_ODAK = "kocum_odak"
    const val NO_SERVIS = 5651
    const val NO_UYARI = 5652
    const val NO_ODAK = 5653
    const val VAKIT = "kocum.nobet.VAKIT"
    const val ARA = "kocum.nobet.ARA"
    const val BUGUN = "kocum.nobet.BUGUN"
    const val ARA_MS = 10 * 60 * 1000L

    /// Servis öldürülürse en geç bu kadar sonra geri gelir.
    private const val YOKLA_MS = 15 * 60 * 1000L

    private fun depo(c: Context) = c.getSharedPreferences("kocum_nobet", Context.MODE_PRIVATE)

    fun yaz(c: Context, liste: String, ayar: String) {
        depo(c).edit().putString("liste", JSONArray(liste).toString()).putString("ayar", JSONObject(ayar).toString()).apply()
    }

    fun ayar(c: Context): JSONObject = try {
        JSONObject(depo(c).getString("ayar", "{}") ?: "{}")
    } catch (t: Throwable) {
        JSONObject()
    }

    private fun liste(c: Context): JSONArray = try {
        JSONArray(depo(c).getString("liste", "[]") ?: "[]")
    } catch (t: Throwable) {
        JSONArray()
    }

    fun araBitis(c: Context): Long = depo(c).getLong("ara", 0L)

    fun ara(c: Context, bitis: Long) {
        depo(c).edit().putLong("ara", bitis).apply()
    }

    /// Şu an süren pencere; yoksa null.
    fun simdiki(c: Context): JSONObject? {
        val simdi = System.currentTimeMillis()
        val l = liste(c)
        for (i in 0 until l.length()) {
            val p = l.optJSONObject(i) ?: continue
            if (p.optLong("bas") <= simdi && simdi < p.optLong("bit")) return p
        }
        return null
    }

    private fun sonraki(c: Context): Long {
        val simdi = System.currentTimeMillis()
        val p = simdiki(c)
        if (p != null) return minOf(p.optLong("bit"), simdi + YOKLA_MS)
        var en = Long.MAX_VALUE
        val l = liste(c)
        for (i in 0 until l.length()) {
            val b = l.optJSONObject(i)?.optLong("bas") ?: continue
            if (b > simdi && b < en) en = b
        }
        return en
    }

    /// Sıradaki uyanmayı kurar ve pencere sürüyorsa servisi başlatır, bittiyse durdurur.
    fun kur(c: Context) {
        val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = yayin(c, VAKIT)
        val z = sonraki(c)
        if (z == Long.MAX_VALUE) {
            m.cancel(pi)
        } else {
            try {
                if (KocumAlarmlar.tamZaman(c)) m.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
                else m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
            } catch (t: SecurityException) {
                m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
            }
        }
        if (simdiki(c) != null) baslat(c, null) else KocumNobetServisi.canli?.bitir()
    }

    fun baslat(c: Context, dene: JSONObject?) {
        val i = Intent(c, KocumNobetServisi::class.java)
        if (dene != null) i.putExtra("dene", dene.toString())
        try {
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        } catch (t: Throwable) {
            // Android arka planda izin vermedi: sıradaki alarm yeniden dener.
        }
    }

    fun yayin(c: Context, eylem: String): PendingIntent =
        PendingIntent.getBroadcast(c, 0, Intent(c, KocumNobetAlici::class.java).setAction(eylem), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun kullanimIzni(c: Context): Boolean {
        val ops = c.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        @Suppress("DEPRECATION")
        return ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName) == AppOpsManager.MODE_ALLOWED
    }

    fun ustteIzni(c: Context): Boolean = Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(c)

    /// Hep serbest: ana ekran, telefon, saat, kamera, ayarlar ve sistemin seçicileri.
    fun hepSerbest(c: Context): HashSet<String> {
        val out = hashSetOf(
            c.packageName, "android", "com.android.systemui", "com.android.settings", "com.android.server.telecom", "com.android.phone",
            "com.android.incallui", "com.samsung.android.incallui", "com.android.permissioncontroller", "com.google.android.permissioncontroller",
            "com.android.documentsui", "com.google.android.documentsui", "com.google.android.providers.media.module", "com.android.providers.media.module",
            "com.android.packageinstaller", "com.google.android.packageinstaller"
        )
        val pm = c.packageManager
        val sorular = listOf(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
            Intent(Intent.ACTION_DIAL),
            Intent(AlarmClock.ACTION_SHOW_ALARMS),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        )
        for (i in sorular) {
            try {
                val p = pm.resolveActivity(i, 0)?.activityInfo?.packageName
                if (p != null) out.add(p)
            } catch (t: Throwable) {
            }
        }
        if (Build.VERSION.SDK_INT >= 23) {
            try {
                (c.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).defaultDialerPackage?.let { out.add(it) }
            } catch (t: Throwable) {
            }
        }
        return out
    }

    /// Odak modunda hiç kapatılmayanlar: hep serbest olanlar, mesaj uygulaması ve WhatsApp.
    fun kapatilamaz(c: Context): HashSet<String> {
        val out = hepSerbest(c)
        out.add("com.whatsapp")
        out.add("com.whatsapp.w4b")
        try {
            Telephony.Sms.getDefaultSmsPackage(c)?.let { out.add(it) }
        } catch (t: Throwable) {
        }
        return out
    }
}

/// Alarm niteliğinde titreşim: sessizde ve pil tasarrufunda da çalışır.
object KocumTitresim {
    /// Kısa boşluklu kesintisiz titreşim; [dur] diyene kadar sürer.
    val SUREKLI = longArrayOf(0, 900, 100)
    val SON = longArrayOf(0, 120, 90, 420)

    private fun v(c: Context): Vibrator {
        @Suppress("DEPRECATION")
        return c.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

    fun ver(c: Context, desen: LongArray, surekli: Boolean) {
        try {
            val t = v(c)
            if (!t.hasVibrator()) return
            val tekrar = if (surekli) 0 else -1
            if (Build.VERSION.SDK_INT >= 33) {
                t.vibrate(VibrationEffect.createWaveform(desen, tekrar), VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
                return
            }
            val nitelik = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            @Suppress("DEPRECATION")
            if (Build.VERSION.SDK_INT >= 26) t.vibrate(VibrationEffect.createWaveform(desen, tekrar), nitelik) else t.vibrate(desen, tekrar, nitelik)
        } catch (t: Throwable) {
        }
    }

    fun dur(c: Context) {
        try {
            v(c).cancel()
        } catch (t: Throwable) {
        }
    }

    /// "yok": telefonda titreşim motoru yok. "kapali": telefonun ayarından kapatılmış (Android 13+ söyler).
    fun durum(c: Context): String = try {
        if (!v(c).hasVibrator()) "yok"
        else if (Build.VERSION.SDK_INT >= 33 && Settings.System.getInt(c.contentResolver, Settings.System.VIBRATE_ON, 1) == 0) "kapali"
        else "acik"
    } catch (t: Throwable) {
        "acik"
    }
}

class KocumNobetAlici : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        when (i.action) {
            KocumNobet.ARA -> KocumNobet.ara(c, maxOf(KocumNobet.araBitis(c), System.currentTimeMillis() + KocumNobet.ARA_MS))
            KocumNobet.BUGUN -> KocumNobet.ara(c, KocumAlarmlar.geceYarisi())
            else -> {
                KocumNobet.kur(c)
                return
            }
        }
        KocumNobetServisi.canli?.sus()
        KocumNobetEkrani.canli?.finish()
    }
}

class KocumNobetServisi : Service() {
    companion object {
        @Volatile
        var canli: KocumNobetServisi? = null
        private const val BAK_MS = 2000L

        /// Engelli uygulama hemen görülsün diye engel penceresinde daha sık bakılır.
        private const val ENGEL_BAK_MS = 400L
        private const val BILDIRIM_MS = 15000L
        private const val SAYFA_MS = 60000L

        /// Serbest olmayan uygulamada bu kadar durunca uyarı başlar.
        private const val SABIR_MS = 6000L
        private const val DENE_MS = 20000L
    }

    private val el = Handler(Looper.getMainLooper())
    private var serbest = HashSet<String>()
    private var onde: String? = null
    private var okunan = 0L
    private var kacak = 0L
    private var sonBildirim = 0L
    private var sonSayfa = 0L
    private var uyariyor = false
    private var yanik = false
    private var flasDonuyor = false
    private var titriyor = false
    private var engelli = HashSet<String>()

    /// Çıkarma sürerken aynı açılış ikinci kez işlenmesin.
    private var cikarilan = 0L
    private var cikarilanPaket: String? = null

    /// Kapatılan son açılışın anı: kayıtta yeniden okunan aynı olay atlanır.
    private var islenen = 0L

    /// Öndeki uygulamanın öne geldiği an.
    private var ondeZaman = 0L
    private var flasId: String? = null
    private var deneBitis = 0L
    private var deneAyar: JSONObject? = null

    private val ekranAlici = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (i.action == Intent.ACTION_SCREEN_OFF) {
                sus()
                KocumNobetEkrani.canli?.finish()
                el.removeCallbacks(bak)
            } else {
                basla()
            }
        }
    }

    private val bak: Runnable = object : Runnable {
        override fun run() {
            if (tik()) el.postDelayed(this, if (engelVakti()) ENGEL_BAK_MS else BAK_MS)
        }
    }

    private val flasDongu: Runnable = object : Runnable {
        override fun run() {
            val id = flasId
            if (!flasDonuyor || id == null) return
            try {
                (getSystemService(Context.CAMERA_SERVICE) as CameraManager).setTorchMode(id, !yanik)
                yanik = !yanik
                el.postDelayed(this, if (yanik) 400L else 600L)
            } catch (t: Throwable) {
                // Kamera meşgul: flaşsız sürer.
                flasDonuyor = false
                yanik = false
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        canli = this
        val f = IntentFilter(Intent.ACTION_SCREEN_OFF)
        f.addAction(Intent.ACTION_SCREEN_ON)
        f.addAction(Intent.ACTION_USER_PRESENT)
        registerReceiver(ekranAlici, f)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            onPlan()
        } catch (t: Throwable) {
            // Android arka planda izin vermedi: 15 dakikalık alarm yeniden dener.
            stopSelf()
            return START_NOT_STICKY
        }
        intent?.getStringExtra("dene")?.let {
            deneAyar = JSONObject(it)
            deneBitis = System.currentTimeMillis() + DENE_MS
            sonBildirim = 0L
            sonSayfa = 0L
        }
        serbest = KocumNobet.hepSerbest(this)
        val l = KocumNobet.ayar(this).optJSONArray("izinli")
        if (l != null) for (i in 0 until l.length()) serbest.add(l.optString(i))
        engelli = HashSet()
        val hep = KocumNobet.kapatilamaz(this)
        val e = KocumNobet.ayar(this).optJSONArray("engelli")
        if (e != null) for (i in 0 until e.length()) e.optString(i).let { if (!hep.contains(it)) engelli.add(it) }
        basla()
        return START_STICKY
    }

    private fun basla() {
        el.removeCallbacks(bak)
        el.post(bak)
    }

    private fun kanallar(): NotificationManager {
        val m = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            val k = NotificationChannel(KocumNobet.KANAL, "Telefonu bırak uyarısı", NotificationManager.IMPORTANCE_HIGH)
            k.description = "Çalışma saatinde ve ödev bitene kadar"
            k.setSound(null, null)
            // Titreşimi servis verir: uyarı sürdükçe kesilmez.
            k.enableVibration(false)
            m.createNotificationChannel(k)
            m.deleteNotificationChannel(KocumNobet.ESKI_KANAL)
            val s = NotificationChannel(KocumNobet.KANAL_SESSIZ, "Telefon nöbeti", NotificationManager.IMPORTANCE_LOW)
            s.description = "Nöbet sürerken duran sessiz bildirim"
            m.createNotificationChannel(s)
            val o = NotificationChannel(KocumNobet.KANAL_ODAK, "Odak modu", NotificationManager.IMPORTANCE_LOW)
            o.description = "Kapatılan uygulamayı sessizce söyler"
            o.setSound(null, null)
            o.enableVibration(false)
            m.createNotificationChannel(o)
        }
        return m
    }

    @Suppress("DEPRECATION")
    private fun kurucu(kanal: String): Notification.Builder =
        (if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, kanal) else Notification.Builder(this).setPriority(if (kanal == KocumNobet.KANAL) Notification.PRIORITY_MAX else Notification.PRIORITY_LOW))
            .setSmallIcon(R.drawable.ic_bildirim)
            .setColor(Color.rgb(26, 115, 232))

    private fun ac(): PendingIntent? {
        val i = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        return PendingIntent.getActivity(this, 2, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    @Suppress("DEPRECATION")
    private fun dugmeler(b: Notification.Builder) {
        b.addAction(Notification.Action.Builder(null, "10 dakika ara", KocumNobet.yayin(this, KocumNobet.ARA)).build())
        b.addAction(Notification.Action.Builder(null, "Bugünlük kapat", KocumNobet.yayin(this, KocumNobet.BUGUN)).build())
    }

    private fun onPlan() {
        kanallar()
        val p = KocumNobet.simdiki(this)
        val b = kurucu(KocumNobet.KANAL_SESSIZ)
            .setContentTitle(p?.optString("baslik") ?: "Telefon nöbeti")
            .setContentText(p?.optString("metin") ?: "")
            .setContentIntent(ac())
            .setOngoing(true)
        // Odak saatinde ara verme düğmesi yoktur.
        if (p == null || p.optBoolean("uyar", true)) dugmeler(b)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(KocumNobet.NO_SERVIS, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(KocumNobet.NO_SERVIS, b.build())
        }
    }

    /// Koçum'un kendi ekranı önde mi (uyarı sayfası sayılmaz).
    private fun kocumOnde(): Boolean {
        if (KocumNobetEkrani.gorunur) return false
        val d = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(d)
        return d.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    }

    /// Kullanım kaydından öndeki uygulama. Yalnız son okumadan bu yana olanlara bakılır.
    private fun ondekiUygulama(): String? {
        val simdi = System.currentTimeMillis()
        val bas = if (okunan == 0L) simdi - 6 * 60 * 60 * 1000L else okunan - 1000L
        val olaylar = (getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager).queryEvents(bas, simdi)
        val e = UsageEvents.Event()
        while (olaylar.hasNextEvent()) {
            olaylar.getNextEvent(e)
            // 1: ön plana geldi. Uyarı sayfası Koçum'un paketindedir; altındaki uygulama değişmiş sayılmaz.
            if (e.eventType == 1 && e.timeStamp > islenen && !(e.packageName == packageName && (e.className ?: "").endsWith("KocumNobetEkrani"))) {
                onde = e.packageName
                ondeZaman = e.timeStamp
                cikarilanPaket = null
            }
        }
        okunan = simdi
        return onde
    }

    private fun ekranKullaniliyor(): Boolean {
        if (!(getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive) return false
        return !(getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked
    }

    private fun engelVakti(): Boolean = engelli.isNotEmpty() && KocumNobet.simdiki(this)?.optBoolean("engel") == true

    /// Seçili uygulama öndeyse ana ekrana dönülür ve nedeni gösterilir. true: çıkarıldı.
    private fun cikar(p: JSONObject): Boolean {
        val simdi = System.currentTimeMillis()
        if (!ekranKullaniliyor() || !KocumNobet.kullanimIzni(this) || !KocumNobet.ustteIzni(this)) return false
        // Görüşme (WhatsApp ve benzeri de) ve çalan alarm bölünmez.
        if ((getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode != AudioManager.MODE_NORMAL) return false
        if (KocumAlarmServisi.canli != null) return false
        if (KocumNobetEkrani.gorunur && KocumNobetEkrani.engel) return true
        var paket = ondekiUygulama()
        // Üç saniyede ana ekran gelmediyse yeniden denenir.
        if (paket == null && simdi - cikarilan > 3000L) paket = cikarilanPaket
        if (paket == null || !engelli.contains(paket)) return false
        cikarilan = simdi
        cikarilanPaket = paket
        // Yeni bir açılış olayı gelene kadar aynı açılış yeniden işlenmez.
        onde = null
        islenen = maxOf(islenen, ondeZaman)
        val ad = try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(paket, 0)).toString()
        } catch (t: Throwable) {
            "Bu uygulama"
        }
        try {
            startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            startActivity(
                Intent(this, KocumNobetEkrani::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
                    .putExtra("engel", ad)
                    .putExtra("baslik", p.optString("baslik"))
                    .putExtra("metin", p.optString("metin"))
            )
        } catch (t: Throwable) {
            return false
        }
        android.util.Log.i("KocumNobet", "cikarildi " + paket + " ms=" + (System.currentTimeMillis() - ondeZaman))
        val b = kurucu(KocumNobet.KANAL_ODAK)
            .setContentTitle(ad + " şimdi kapalı")
            .setContentText(p.optString("baslik") + ": " + p.optString("metin"))
            .setContentIntent(ac())
            .setAutoCancel(true)
        kanallar().notify(KocumNobet.NO_ODAK, b.build())
        return true
    }

    private fun kaciyor(): Boolean {
        if (!ekranKullaniliyor()) return false
        if ((getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode != AudioManager.MODE_NORMAL) return false
        if (KocumAlarmServisi.canli != null) return false
        if (kocumOnde()) return false
        // İzin yoksa hangi uygulama olduğu bilinmez: uyar() o zaman yalnız bildirim gönderir.
        if (!KocumNobet.kullanimIzni(this)) return true
        val p = ondekiUygulama() ?: return false
        return !serbest.contains(p)
    }

    /// false: servis bitti.
    private fun tik(): Boolean {
        val simdi = System.currentTimeMillis()
        if (simdi < deneBitis) {
            uyar(JSONObject().put("baslik", "Deneme").put("metin", "Çalışma saatinde telefon böyle uyarır."), deneAyar ?: JSONObject())
            return true
        }
        if (deneBitis != 0L) {
            deneBitis = 0L
            sus()
            KocumNobetEkrani.canli?.finish()
        }
        val p = KocumNobet.simdiki(this)
        if (p == null) {
            bitir()
            return false
        }
        val arada = simdi < KocumNobet.araBitis(this)
        // Ara vermek uyarıyı susturur, engelli uygulamayı açmaz.
        if (p.optBoolean("engel") && engelli.isNotEmpty() && cikar(p)) {
            sus()
            return true
        }
        if (arada || !p.optBoolean("uyar", true) || !kaciyor()) {
            sus()
            return true
        }
        if (kacak == 0L) kacak = simdi
        if (simdi - kacak >= SABIR_MS) uyar(p, KocumNobet.ayar(this))
        return true
    }

    /// "10 dakika ara" düğmesi bir yerde görünebiliyor mu. Görünmüyorsa flaş da yanmaz.
    private fun bildirimGorunur(): Boolean {
        val m = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 24 && !m.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 26 || m.getNotificationChannel(KocumNobet.KANAL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun uyar(p: JSONObject, ayar: JSONObject) {
        uyariyor = true
        if (ayar.optBoolean("titresim", true) && !titriyor && (bildirimGorunur() || KocumNobet.ustteIzni(this))) {
            titriyor = true
            KocumTitresim.ver(this, KocumTitresim.SUREKLI, true)
        }
        val simdi = System.currentTimeMillis()
        val tam = simdi < deneBitis || KocumNobet.kullanimIzni(this)
        if (tam && ayar.optBoolean("flas", true) && !flasDonuyor && (bildirimGorunur() || KocumNobet.ustteIzni(this))) {
            flasId = flasId ?: KocumAlarmlar.flasKamerasi(this)
            if (flasId != null) {
                flasDonuyor = true
                el.post(flasDongu)
            }
        }
        val ekran = Intent(this, KocumNobetEkrani::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
            .putExtra("baslik", p.optString("baslik"))
            .putExtra("metin", p.optString("metin"))
        if (simdi - sonBildirim >= BILDIRIM_MS && !KocumNobetEkrani.gorunur) {
            sonBildirim = simdi
            val m = kanallar()
            val b = kurucu(KocumNobet.KANAL)
                .setContentTitle("Telefonu bırak: " + p.optString("baslik"))
                .setContentText(p.optString("metin"))
                .setCategory(Notification.CATEGORY_ALARM)
                .setContentIntent(ac())
                .setAutoCancel(true)
            dugmeler(b)
            // Aynı bildirim yeniden çıksın diye önce kaldırılır.
            m.cancel(KocumNobet.NO_UYARI)
            m.notify(KocumNobet.NO_UYARI, b.build())
        }
        if (tam && simdi - sonSayfa >= SAYFA_MS && !KocumNobetEkrani.gorunur && KocumNobet.ustteIzni(this)) {
            sonSayfa = simdi
            try {
                startActivity(ekran)
            } catch (t: Throwable) {
            }
        }
    }

    /// Uyarıyı keser; nöbet sürer.
    fun sus() {
        kacak = 0L
        if (!uyariyor) return
        uyariyor = false
        sonBildirim = 0L
        if (titriyor) KocumTitresim.dur(this)
        titriyor = false
        flasDonuyor = false
        el.removeCallbacks(flasDongu)
        val id = flasId
        if (yanik && id != null) {
            try {
                (getSystemService(Context.CAMERA_SERVICE) as CameraManager).setTorchMode(id, false)
            } catch (t: Throwable) {
            }
        }
        yanik = false
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(KocumNobet.NO_UYARI)
    }

    fun bitir() {
        if (System.currentTimeMillis() < deneBitis) return
        el.removeCallbacksAndMessages(null)
        sus()
        KocumNobetEkrani.canli?.finish()
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(KocumNobet.NO_ODAK)
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        el.removeCallbacksAndMessages(null)
        sus()
        unregisterReceiver(ekranAlici)
        canli = null
        super.onDestroy()
    }
}

/// Tam sayfa uyarı ("diğer uygulamaların üzerinde göster" izniyle).
class KocumNobetEkrani : Activity() {
    companion object {
        @Volatile
        var canli: KocumNobetEkrani? = null

        @Volatile
        var gorunur = false

        /// Görünen sayfa odak modunun mu (nöbet uyarısı değil).
        @Volatile
        var engel = false
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        canli = this
        ciz(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ciz(intent)
    }

    override fun onStart() {
        super.onStart()
        gorunur = true
    }

    override fun onStop() {
        gorunur = false
        super.onStop()
    }

    private fun yazi(metin: String, boy: Float, renk: Int): TextView {
        val t = TextView(this)
        t.text = metin
        t.textSize = boy
        t.setTextColor(renk)
        t.gravity = Gravity.CENTER
        t.setPadding(0, 0, 0, 48)
        return t
    }

    private fun dugme(metin: String, bas: () -> Unit): Button {
        val d = Button(this)
        d.text = metin
        d.isAllCaps = false
        d.textSize = 18f
        d.setPadding(48, 36, 48, 36)
        d.setOnClickListener { bas() }
        return d
    }

    private fun ciz(i: Intent) {
        val l = LinearLayout(this)
        l.orientation = LinearLayout.VERTICAL
        l.gravity = Gravity.CENTER
        l.setBackgroundColor(Color.rgb(11, 18, 32))
        l.setPadding(64, 64, 64, 64)
        val engel = i.getStringExtra("engel")
        KocumNobetEkrani.engel = engel != null
        l.addView(yazi(if (engel == null) "Telefonu bırak" else engel + " şimdi kapalı", 32f, Color.WHITE))
        l.addView(yazi((i.getStringExtra("baslik") ?: "") + ": " + (i.getStringExtra("metin") ?: ""), 20f, Color.rgb(200, 210, 230)))
        if (engel == null) l.addView(yazi("Ekranı kapatınca susar.", 16f, Color.rgb(160, 172, 196)))
        val en = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        l.addView(dugme("Koçum'u aç") {
            packageManager.getLaunchIntentForPackage(packageName)?.let { startActivity(it) }
            finish()
        }, en)
        if (engel == null) l.addView(dugme("10 dakika ara") { sendBroadcast(Intent(this, KocumNobetAlici::class.java).setAction(KocumNobet.ARA)) }, en)
        if (engel == null) l.addView(dugme("Bugünlük kapat") { sendBroadcast(Intent(this, KocumNobetAlici::class.java).setAction(KocumNobet.BUGUN)) }, en)
        setContentView(l)
    }

    override fun onDestroy() {
        if (canli === this) canli = null
        super.onDestroy()
    }
}

/// Kanal "kocum/nobet".
class KocumNobetPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, SensorEventListener {
    private var channel: MethodChannel? = null
    private var ctx: Context? = null
    private var bekleyen: MethodChannel.Result? = null
    /// Yer çekimi ve titreşim gürültüsü ayrılmış hareket (g).
    private val cekim = FloatArray(3)
    private val hareket = FloatArray(3)
    private var ilkOrnek = true
    private var sonOrnek = 0L
    private var sonHareket = 0L
    private var sonHaber = 0L
    private var toplam = 0f
    private var titriyor = false

    /// Ele basılı tutuluyor (Dart söyler).
    private var basili = false

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/nobet").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        birak(false)
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
    }

    private fun sensorler(c: Context) = c.getSystemService(Context.SENSOR_SERVICE) as SensorManager

    private fun birak(oldu: Boolean) {
        val c = ctx
        if (c != null) sensorler(c).unregisterListener(this)
        basili = false
        titresimAyarla(false)
        toplam = 0f
        ilkOrnek = true
        val r = bekleyen
        bekleyen = null
        r?.success(oldu)
    }

    private fun titresimAyarla(acik: Boolean) {
        val c = ctx ?: return
        if (acik == titriyor) return
        titriyor = acik
        if (acik) KocumTitresim.ver(c, KocumTitresim.SUREKLI, true) else KocumTitresim.dur(c)
    }

    override fun onAccuracyChanged(s: Sensor?, d: Int) {}

    /// Sallandığı sürece titrer ve ilerler; durunca titreşim kesilir, ilerleme yavaşça geri gider.
    override fun onSensorChanged(e: SensorEvent) {
        val simdi = System.currentTimeMillis()
        for (n in 0..2) {
            val v = e.values[n] / SensorManager.GRAVITY_EARTH
            if (ilkOrnek) {
                cekim[n] = v
                hareket[n] = 0f
            } else {
                cekim[n] = cekim[n] * 0.9f + v * 0.1f
                // Motorun kendi titreşimi (150 Hz ve üstü) ortalamada kaybolur, elin hareketi kalır.
                hareket[n] = hareket[n] * 0.5f + (v - cekim[n]) * 0.5f
            }
        }
        val gecen = if (ilkOrnek) 0L else minOf(simdi - sonOrnek, 100L)
        ilkOrnek = false
        sonOrnek = simdi
        val en = hareket.maxByOrNull { Math.abs(it) } ?: 0f
        if (Math.abs(en) >= 0.7f) sonHareket = simdi
        val sallaniyor = simdi - sonHareket < 350L
        toplam = if (sallaniyor) toplam + gecen else maxOf(0f, toplam - gecen * 0.5f)
        titresimAyarla(sallaniyor || basili)
        val oran = minOf(1f, toplam / 1500f)
        if (simdi - sonHaber >= 30L) {
            sonHaber = simdi
            channel?.invokeMethod("hareket", mapOf("g" to en.toDouble(), "oran" to oran.toDouble()))
        }
        if (oran < 1f) return
        birak(true)
        ctx?.let { KocumTitresim.ver(it, KocumTitresim.SON, false) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (c == null) {
            result.error("yok", "Uygulama hazır değil", null)
            return
        }
        try {
            when (call.method) {
                "kur" -> {
                    KocumNobet.yaz(c, call.argument<String>("liste") ?: "[]", call.argument<String>("ayar") ?: "{}")
                    KocumNobet.kur(c)
                    result.success(null)
                }
                "dene" -> {
                    KocumNobet.baslat(c, JSONObject(call.argument<String>("ayar") ?: "{}"))
                    result.success(null)
                }
                "araBitir" -> {
                    KocumNobet.ara(c, 0L)
                    result.success(null)
                }
                "durum" -> result.success(mapOf("kullanim" to KocumNobet.kullanimIzni(c), "ustte" to KocumNobet.ustteIzni(c), "ara" to KocumNobet.araBitis(c)))
                "ustteAc" -> {
                    if (Build.VERSION.SDK_INT >= 23) {
                        c.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + c.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    result.success(null)
                }
                "salla" -> {
                    birak(false)
                    val s = sensorler(c).getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
                    if (s == null) {
                        result.success(null)
                    } else {
                        bekleyen = result
                        sensorler(c).registerListener(this, s, SensorManager.SENSOR_DELAY_GAME)
                    }
                }
                // Sallayamayan ele basılı tutar: titreşim aynı, süreyi Dart sayar.
                "titret" -> {
                    if (call.argument<Boolean>("son") == true) {
                        basili = false
                        titresimAyarla(false)
                        KocumTitresim.ver(c, KocumTitresim.SON, false)
                    } else {
                        basili = call.argument<Boolean>("acik") == true
                        titresimAyarla(basili)
                    }
                    result.success(null)
                }
                "titresim" -> result.success(KocumTitresim.durum(c))
                "sallaBirak" -> {
                    birak(false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            result.error("nobet", t.javaClass.simpleName, null)
        }
    }
}
''';
