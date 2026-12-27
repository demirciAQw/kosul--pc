/// Titreşimli, flaşlı ve (ses seçildiyse) sesli alarmlar için Android yaması.
///
/// Neden yerel kod: bildirim eklentisi döngüde ses çalamaz, tek dokunuşla kilit ekranından
/// kapatılamaz ve okunan metni (telefonun sesi) destekleyemez. Yeni bağımlılık yok (platform API).
///
/// Akış: Dart çalış listesini verir ([kanal] `kur`); liste cihazda saklanır, `setAlarmClock` ile
/// sıradakiler kurulur. Saat gelince alıcı kısa bir ön plan servisi başlatır: ses, titreşim ve
/// kilit ekranında "Kapat". En çok ayarlanan süre kadar çalar, sonra kendiliğinden susar. Telefon
/// yeniden başlayınca, saat değişince ve uygulama güncellenince liste yeniden kurulur.
///
/// Ses seçilmediyse alarm yalnız titrer ve kamera flaşını yakıp söndürür (saniyede bir: hızlı yanıp
/// sönme ışığa duyarlı kişide nöbet başlatabilir). `CameraManager.setTorchMode` kamera izni istemez.
///
/// Sessizlik: telefon sessizde ya da titreşimdeyken ses çıkmaz (ayar açılmadıkça; uyanma alarmı
/// hariç), görüşme sırasında yalnız titrer, uygulamanın bildirimleri kapalıysa hiç çalmaz.
///
/// Servis türü `mediaPlayback` + `USAGE_ALARM`: tam zamanlı alarmdan başlatılan servis arka planda
/// ses çalabilir. Fonksiyonlar saf ve idempotenttir; test/alarm_patch_test.dart ile denenir.
library;

const alarmRegisterCall = 'flutterEngine.plugins.add(KocumAlarmPlugin())';

String patchAlarmMainActivity(String source) {
  if (source.contains(alarmRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$alarmRegisterCall',
  );
}

const _izinler = [
  '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>',
  '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>',
  '<uses-permission android:name="android.permission.USE_EXACT_ALARM"/>',
  '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" android:maxSdkVersion="32"/>',
  '<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>',
  '<uses-permission android:name="android.permission.VIBRATE"/>',
  '<uses-permission android:name="android.permission.WAKE_LOCK"/>',
];

String patchAlarmManifest(String manifest) {
  var s = manifest;
  for (final izin in _izinler) {
    final ad = RegExp(r'android\.permission\.[A-Z_]+"').firstMatch(izin)![0]!;
    if (!s.contains(ad)) s = s.replaceFirst('<application', '$izin\n    <application');
  }
  const sorgu = '        <intent>\n            <action android:name="android.intent.action.TTS_SERVICE"/>\n        </intent>';
  if (!s.contains('android.intent.action.TTS_SERVICE')) {
    s = s.contains('<queries>')
        ? s.replaceFirst('<queries>', '<queries>\n$sorgu')
        : s.replaceFirst('</manifest>', '    <queries>\n$sorgu\n    </queries>\n</manifest>');
  }
  if (!s.contains('KocumAlarmServisi')) {
    s = s.replaceFirst('</application>', '''
        <service android:exported="false" android:foregroundServiceType="mediaPlayback" android:name=".KocumAlarmServisi" />
        <receiver android:exported="false" android:name=".KocumAlarmAlici">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        <activity
            android:exported="false"
            android:name=".KocumAlarmEkrani"
            android:excludeFromRecents="true"
            android:launchMode="singleInstance"
            android:showWhenLocked="true"
            android:taskAffinity=""
            android:theme="@android:style/Theme.DeviceDefault.NoActionBar"
            android:turnScreenOn="true" />
    </application>''');
  }
  return s;
}

/// Kotlin dosyası. Dart `\'\'\'` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
String alarmKotlin(String package) => '''
package $package

import android.app.Activity
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.Gravity
import android.view.KeyEvent
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/// Koçum: çalışma alarmları (tool/alarm_patch.dart).
object KocumAlarmlar {
    const val KANAL = "kocum_alarm"
    const val NO = 5601
    const val CAL = "kocum.alarm.CAL"
    const val KAPAT = "kocum.alarm.KAPAT"
    const val BUGUN_SUS = "kocum.alarm.BUGUN_SUS"
    private const val ILK_KOD = 5610
    private const val ADET = 8

    /// Bu kadar geç gelen alarm artık işe yaramaz: çalmaz.
    private const val GEC_MS = 10 * 60 * 1000L

    private fun depo(c: Context) = c.getSharedPreferences("kocum_alarm", Context.MODE_PRIVATE)

    fun liste(c: Context): JSONArray = try {
        JSONArray(depo(c).getString("liste", "[]") ?: "[]")
    } catch (t: Throwable) {
        JSONArray()
    }

    fun ayar(c: Context): JSONObject = try {
        JSONObject(depo(c).getString("ayar", "{}") ?: "{}")
    } catch (t: Throwable) {
        JSONObject()
    }

    fun yaz(c: Context, liste: JSONArray, ayar: JSONObject) {
        depo(c).edit().putString("liste", liste.toString()).putString("ayar", ayar.toString()).apply()
    }

    /// Süren oturumun başlangıcı (0: oturum yok).
    fun oturum(c: Context, bas: Long) {
        depo(c).edit().putLong("oturumBas", bas).apply()
    }

    /// Kapatılması unutulmuş oturum alarmları susturmasın: en çok dört saat sayılır.
    fun oturumAcik(c: Context): Boolean {
        val gecen = System.currentTimeMillis() - depo(c).getLong("oturumBas", 0L)
        return gecen >= 0 && gecen < 4 * 60 * 60 * 1000L
    }

    fun susBitis(c: Context): Long = depo(c).getLong("sus", 0L)

    fun sus(c: Context, bitis: Long) {
        depo(c).edit().putLong("sus", bitis).apply()
    }

    fun geceYarisi(): Long {
        val k = Calendar.getInstance()
        k.add(Calendar.DAY_OF_YEAR, 1)
        k.set(Calendar.HOUR_OF_DAY, 0)
        k.set(Calendar.MINUTE, 0)
        k.set(Calendar.SECOND, 0)
        k.set(Calendar.MILLISECOND, 0)
        return k.timeInMillis
    }

    /// Son olaylar (çaldı, atlandı): "alarm neden çalmadı" sorusuna cevap.
    fun kayit(c: Context, baslik: String, ne: String) {
        val eski = kayitlar(c)
        val yeni = JSONArray()
        yeni.put(JSONObject().put("zaman", System.currentTimeMillis()).put("baslik", baslik).put("ne", ne))
        for (i in 0 until minOf(eski.length(), 19)) yeni.put(eski.get(i))
        depo(c).edit().putString("kayit", yeni.toString()).apply()
    }

    fun kayitlar(c: Context): JSONArray = try {
        JSONArray(depo(c).getString("kayit", "[]") ?: "[]")
    } catch (t: Throwable) {
        JSONArray()
    }

    fun tamZaman(c: Context): Boolean {
        val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return Build.VERSION.SDK_INT < 31 || m.canScheduleExactAlarms()
    }

    private fun niyet(c: Context, kod: Int, alarm: JSONObject?): PendingIntent? {
        val i = Intent(c, KocumAlarmAlici::class.java).setAction(CAL)
        if (alarm != null) i.putExtra("alarm", alarm.toString())
        val bayrak = if (alarm == null) PendingIntent.FLAG_NO_CREATE else PendingIntent.FLAG_UPDATE_CURRENT
        return PendingIntent.getBroadcast(c, kod, i, bayrak or PendingIntent.FLAG_IMMUTABLE)
    }

    /// Sıradaki alarmları kurar; öncekiler iptal edilir. Kurulan sayısı döner.
    fun kur(c: Context): Int {
        val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (n in 0 until ADET) niyet(c, ILK_KOD + n, null)?.let { m.cancel(it); it.cancel() }
        val simdi = System.currentTimeMillis()
        val l = liste(c)
        val ac = c.packageManager.getLaunchIntentForPackage(c.packageName)
        var n = 0
        for (i in 0 until l.length()) {
            if (n >= ADET) break
            val a = l.optJSONObject(i) ?: continue
            val z = a.optLong("zaman")
            if (z <= simdi) continue
            val pi = niyet(c, ILK_KOD + n, a) ?: continue
            try {
                if (tamZaman(c)) {
                    val goster = if (ac == null) null else PendingIntent.getActivity(c, 0, ac, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    m.setAlarmClock(AlarmManager.AlarmClockInfo(z, goster), pi)
                } else {
                    m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
                }
            } catch (t: SecurityException) {
                m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
            }
            n++
        }
        return n
    }

    /// Saat geldi: çalmalı mı? Çalmayacaksa nedeni döner.
    fun engel(c: Context, a: JSONObject): String? {
        val simdi = System.currentTimeMillis()
        if (simdi - a.optLong("zaman") > GEC_MS) return "geç kaldı, atlandı"
        if (dersMi(a) && simdi < susBitis(c)) return "bugün susturulmuştu"
        if (a.optLong("bas") > 0 && oturumAcik(c)) return "zaten çalışıyordun"
        val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 24 && !m.areNotificationsEnabled()) return "bildirimler kapalı"
        return null
    }

    fun baslat(c: Context, a: JSONObject) {
        val i = Intent(c, KocumAlarmServisi::class.java).putExtra("alarm", a.toString())
        try {
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        } catch (t: Throwable) {
            // Android servise izin vermedi: hiç olmazsa bildirim görünür.
            val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            m.notify(NO, bildirim(c, a, false))
            kayit(c, a.optString("baslik"), "yalnız bildirim (Android sese izin vermedi)")
        }
    }

    private fun yayin(c: Context, eylem: String): PendingIntent =
        PendingIntent.getBroadcast(c, 0, Intent(c, KocumAlarmAlici::class.java).setAction(eylem), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun bildirim(c: Context, a: JSONObject, canli: Boolean): Notification {
        val b = if (Build.VERSION.SDK_INT >= 26) {
            val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            // Sesi ve titreşimi servis verir: kanalınki kapalı.
            val k = NotificationChannel(KANAL, "Alarmlar", NotificationManager.IMPORTANCE_HIGH)
            k.description = "Çalışma alarmları"
            k.setSound(null, null)
            k.enableVibration(false)
            m.createNotificationChannel(k)
            Notification.Builder(c, KANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(c).setPriority(Notification.PRIORITY_MAX)
        }
        val ekran = Intent(c, KocumAlarmEkrani::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
            .putExtra("baslik", a.optString("baslik"))
            .putExtra("metin", a.optString("metin"))
            .putExtra("ders", dersMi(a))
        val tam = PendingIntent.getActivity(c, 1, ekran, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val kapat = yayin(c, KAPAT)
        @Suppress("DEPRECATION")
        b.setSmallIcon(R.drawable.ic_bildirim)
            .setColor(Color.rgb(26, 115, 232))
            .setContentTitle(a.optString("baslik"))
            .setContentText(a.optString("metin"))
            .setStyle(Notification.BigTextStyle().bigText(a.optString("metin")))
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setDeleteIntent(kapat)
            .setContentIntent(kapat)
            .addAction(Notification.Action.Builder(null, "Kapat", kapat).build())
        // Uykulu bir dokunuş günün bütün alarmlarını susturmasın.
        if (dersMi(a)) b.addAction(Notification.Action.Builder(null, "Bugün sustur", yayin(c, BUGUN_SUS)).build())
        if (canli) b.setFullScreenIntent(tam, true)
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return b.build()
    }

    fun uyanma(a: JSONObject): Boolean = a.optString("tur") == "uyanma"

    /// "Bugün sustur" yalnız ders alarmlarını susturur; öğrencinin ayrıca kurduğu alarm çalar.
    fun dersMi(a: JSONObject): Boolean = a.optString("tur", "ders") == "ders"

    /// Arka kameranın flaşı; yoksa null.
    fun flasKamerasi(c: Context): String? = try {
        val m = c.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        m.cameraIdList.filter { m.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true }
            .sortedBy { if (m.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK) 0 else 1 }
            .firstOrNull()
    } catch (t: Throwable) {
        null
    }

    fun kapat(c: Context) {
        KocumAlarmServisi.canli?.kapat()
        KocumAlarmEkrani.canli?.finish()
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NO)
    }
}

/// Alarm saati, "Kapat" / "Bugün sustur" ve telefonun yeniden başlaması.
class KocumAlarmAlici : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        when (i.action) {
            KocumAlarmlar.CAL -> {
                val a = try {
                    JSONObject(i.getStringExtra("alarm") ?: "{}")
                } catch (t: Throwable) {
                    JSONObject()
                }
                val engel = KocumAlarmlar.engel(c, a)
                if (engel == null) KocumAlarmlar.baslat(c, a) else KocumAlarmlar.kayit(c, a.optString("baslik"), engel)
                KocumAlarmlar.kur(c)
            }
            KocumAlarmlar.KAPAT -> KocumAlarmlar.kapat(c)
            KocumAlarmlar.BUGUN_SUS -> {
                KocumAlarmlar.sus(c, KocumAlarmlar.geceYarisi())
                KocumAlarmlar.kapat(c)
            }
            else -> KocumAlarmlar.kur(c)
        }
    }
}

/// Çalan alarm: titreşim + flaş + (seçildiyse) ses. Kapatılınca ya da süre dolunca biter.
class KocumAlarmServisi : Service() {
    companion object {
        @Volatile
        var canli: KocumAlarmServisi? = null
    }

    private val el = Handler(Looper.getMainLooper())
    private var calar: MediaPlayer? = null
    private var tts: TextToSpeech? = null
    private var titresen: Vibrator? = null
    private var kilit: PowerManager.WakeLock? = null
    private var flas: String? = null
    private var yanik = false
    private var bitti = false
    private var calan: JSONObject? = null
    private var siradaki: JSONObject? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        canli = this
        bitti = false
        val a = try {
            JSONObject(intent?.getStringExtra("alarm") ?: "{}")
        } catch (t: Throwable) {
            JSONObject()
        }
        val c = calan
        // Uyanma alarmı çalarken gelen başka alarm onu susturmaz: bitince çalar.
        if (c != null && KocumAlarmlar.uyanma(c) && !KocumAlarmlar.uyanma(a)) {
            siradaki = a
            onde(c)
            return START_NOT_STICKY
        }
        basla(a)
        return START_NOT_STICKY
    }

    private fun onde(a: JSONObject) {
        val b = KocumAlarmlar.bildirim(this, a, true)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(KocumAlarmlar.NO, b, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(KocumAlarmlar.NO, b)
        }
    }

    private fun basla(a: JSONObject) {
        calan = a
        onde(a)
        el.removeCallbacksAndMessages(null)
        sustur()
        val ayar = a.optJSONObject("ayar") ?: KocumAlarmlar.ayar(this)
        val sn = a.optInt("sure", ayar.optInt("sure", 45)).coerceIn(5, 600)
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        kilit = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "kocum:alarm").also { it.acquire((sn + 5) * 1000L) }
        if (ayar.optBoolean("titresim", true)) titret()
        if (ayar.optBoolean("flas", true)) {
            flas = KocumAlarmlar.flasKamerasi(this)
            if (flas != null) flasla()
        }
        if (sesCikar(a, ayar)) cal(a)
        KocumAlarmlar.kayit(this, a.optString("baslik"), "çaldı: titreşim " + (if (titresen != null) "var" else "yok") + ", flaş " + (if (yanik) "var" else "yok") + ", ses " + (if (calar != null || tts != null) "var" else "yok"))
        el.postDelayed({ kapat() }, sn * 1000L)
    }

    /// Saniyede bir kez yanar. Kamera meşgulse (video çekiliyor) sessizce vazgeçer.
    private fun flasla() {
        val id = flas ?: return
        if (bitti) return
        try {
            (getSystemService(Context.CAMERA_SERVICE) as CameraManager).setTorchMode(id, !yanik)
            yanik = !yanik
            el.postDelayed({ flasla() }, if (yanik) 400L else 600L)
        } catch (t: Throwable) {
            flas = null
        }
    }

    private fun sesCikar(a: JSONObject, ayar: JSONObject): Boolean {
        val m = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (m.mode != AudioManager.MODE_NORMAL) return false
        // Uyanma alarmının seçilmiş sesi, telefon gece sessizdeyken de çalar.
        if (KocumAlarmlar.uyanma(a)) return true
        return m.ringerMode == AudioManager.RINGER_MODE_NORMAL || ayar.optBoolean("sessizde", false)
    }

    private val nitelik: AudioAttributes
        get() = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()

    private fun cal(a: JSONObject) {
        val ses = a.optString("ses", "yok")
        // Öğrencinin kendi dosyası; silinmiş ya da bozulmuşsa dijital saat çalar ki alarm kaçmasın.
        if (ses.startsWith("dosya:")) {
            if (!dosya(Uri.fromFile(java.io.File(ses.substring(6))))) kayitCal(R.raw.kocum_dijital)
            return
        }
        when (ses) {
            "", "yok" -> {}
            "okuma" -> oku(a)
            "sistem" -> {
                val u = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                if (u == null || !dosya(u)) kayitCal(R.raw.kocum_dijital)
            }
            else -> kayitCal(hazir(ses))
        }
    }

    private fun hazir(ses: String): Int = when (ses) {
        "kocum_robot_tembel" -> R.raw.kocum_robot_tembel
        "kocum_robot_besdk" -> R.raw.kocum_robot_besdk
        "kocum_robot_telefon" -> R.raw.kocum_robot_telefon
        "kocum_dijital" -> R.raw.kocum_dijital
        "kocum_zil" -> R.raw.kocum_zil
        "kocum_gong" -> R.raw.kocum_gong
        "kocum_duduk" -> R.raw.kocum_duduk
        "kocum_yukselen" -> R.raw.kocum_yukselen
        else -> R.raw.kocum_robot_otur
    }

    private fun dosya(u: Uri): Boolean = try {
        val p = MediaPlayer()
        p.setAudioAttributes(nitelik)
        p.setDataSource(this, u)
        p.isLooping = true
        p.prepare()
        p.start()
        calar = p
        true
    } catch (t: Throwable) {
        false
    }

    private fun kayitCal(kaynak: Int) {
        dosya(Uri.parse("android.resource://" + packageName + "/" + kaynak))
    }

    /// Telefonun kendi Türkçe sesi; yoksa robot kaydı çalar.
    private fun oku(a: JSONObject) {
        val soz = a.optString("baslik") + ". " + a.optString("metin")
        var t: TextToSpeech? = null
        t = TextToSpeech(applicationContext) { durum ->
            val s = t
            val dil = if (durum == TextToSpeech.SUCCESS && s != null) s.setLanguage(Locale("tr", "TR")) else TextToSpeech.LANG_NOT_SUPPORTED
            if (bitti) {
                s?.shutdown()
            } else if (s == null || dil < TextToSpeech.LANG_AVAILABLE) {
                kayitCal(R.raw.kocum_robot_otur)
            } else {
                s.setAudioAttributes(nitelik)
                s.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) {
                        el.postDelayed({ if (!bitti) s.speak(soz, TextToSpeech.QUEUE_FLUSH, null, "kocum") }, 2500)
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) {
                        el.post { if (!bitti && calar == null) kayitCal(R.raw.kocum_robot_otur) }
                    }
                })
                s.speak(soz, TextToSpeech.QUEUE_FLUSH, null, "kocum")
            }
        }
        tts = t
    }

    private fun titret() {
        @Suppress("DEPRECATION")
        val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        titresen = v
        val desen = longArrayOf(0, 600, 400, 600, 900)
        if (Build.VERSION.SDK_INT >= 26) {
            @Suppress("DEPRECATION")
            v.vibrate(VibrationEffect.createWaveform(desen, 0), nitelik)
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(desen, 0, nitelik)
        }
    }

    private fun sustur() {
        try {
            calar?.stop()
            calar?.release()
        } catch (t: Throwable) {
        }
        calar = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        titresen?.cancel()
        titresen = null
        val id = flas
        flas = null
        if (id != null) {
            try {
                (getSystemService(Context.CAMERA_SERVICE) as CameraManager).setTorchMode(id, false)
            } catch (t: Throwable) {
            }
        }
        yanik = false
        try {
            if (kilit?.isHeld == true) kilit?.release()
        } catch (t: Throwable) {
        }
        kilit = null
    }

    fun kapat() {
        if (bitti) return
        el.removeCallbacksAndMessages(null)
        sustur()
        calan = null
        val s = siradaki
        siradaki = null
        if (s != null) {
            KocumAlarmEkrani.canli?.finish()
            basla(s)
            return
        }
        bitti = true
        KocumAlarmEkrani.canli?.finish()
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        bitti = true
        el.removeCallbacksAndMessages(null)
        sustur()
        canli = null
        super.onDestroy()
    }
}

/// Kilit ekranında tam sayfa: büyük "Kapat". Ses tuşu da kapatır.
class KocumAlarmEkrani : Activity() {
    companion object {
        @Volatile
        var canli: KocumAlarmEkrani? = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        canli = this
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        ciz(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        ciz(intent)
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

    private fun dugme(metin: String, boy: Float, dolgu: Int, bas: () -> Unit): Button {
        val d = Button(this)
        d.text = metin
        d.isAllCaps = false
        d.textSize = boy
        d.setPadding(48, dolgu, 48, dolgu)
        d.setOnClickListener { bas() }
        return d
    }

    private fun ciz(i: Intent) {
        val l = LinearLayout(this)
        l.orientation = LinearLayout.VERTICAL
        l.gravity = Gravity.CENTER
        l.setBackgroundColor(Color.rgb(11, 18, 32))
        l.setPadding(64, 64, 64, 64)
        l.addView(yazi(i.getStringExtra("baslik") ?: "Alarm", 28f, Color.WHITE))
        l.addView(yazi(i.getStringExtra("metin") ?: "", 20f, Color.rgb(200, 210, 230)))
        val en = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        l.addView(dugme("Kapat", 30f, 72) { KocumAlarmlar.kapat(this) }, en)
        if (!i.getBooleanExtra("ders", true)) l.addView(dugme("Bugün sustur", 16f, 24) {
            KocumAlarmlar.sus(this, KocumAlarmlar.geceYarisi())
            KocumAlarmlar.kapat(this)
        }, en)
        setContentView(l)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
            KocumAlarmlar.kapat(this)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onDestroy() {
        if (canli === this) canli = null
        super.onDestroy()
    }
}

/// Kanal "kocum/alarm".
class KocumAlarmPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var ctx: Context? = null

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/alarm").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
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
                    KocumAlarmlar.yaz(c, JSONArray(call.argument<String>("liste") ?: "[]"), JSONObject(call.argument<String>("ayar") ?: "{}"))
                    result.success(KocumAlarmlar.kur(c))
                }
                "dene" -> {
                    val a = JSONObject(call.argument<String>("alarm") ?: "{}")
                    // Denemenin ayarı kendisiyle gider: kurulu alarmların kayıtlı ayarı değişmez.
                    call.argument<String>("ayar")?.let { a.put("ayar", JSONObject(it)) }
                    KocumAlarmlar.baslat(c, a.put("zaman", System.currentTimeMillis()))
                    result.success(null)
                }
                "durdur" -> {
                    KocumAlarmlar.kapat(c)
                    result.success(null)
                }
                "oturum" -> {
                    KocumAlarmlar.oturum(c, call.argument<Number>("bas")?.toLong() ?: 0L)
                    result.success(null)
                }
                "sus" -> {
                    KocumAlarmlar.sus(c, if (call.argument<Boolean>("bugun") == true) KocumAlarmlar.geceYarisi() else 0L)
                    result.success(null)
                }
                "sesUygun" -> result.success(sesUygun(call.argument<String>("yol") ?: ""))
                "durum" -> result.success(durum(c))
                "ayarAc" -> result.success(ayarAc(c, call.argument<String>("tur") ?: ""))
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            result.error("alarm", t.javaClass.simpleName, null)
        }
    }

    private fun sesUygun(yol: String): Boolean {
        val p = MediaPlayer()
        return try {
            p.setDataSource(yol)
            p.prepare()
            p.duration != 0
        } catch (t: Throwable) {
            false
        } finally {
            p.release()
        }
    }

    private fun durum(c: Context): Map<String, Any?> {
        val n = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val p = c.getSystemService(Context.POWER_SERVICE) as PowerManager
        val s = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val kapali = ArrayList<String>()
        if (Build.VERSION.SDK_INT >= 26) {
            for (k in n.notificationChannels) if (k.importance == NotificationManager.IMPORTANCE_NONE) kapali.add(k.name.toString())
        }
        return mapOf(
            "bildirim" to (Build.VERSION.SDK_INT < 24 || n.areNotificationsEnabled()),
            "kapaliKanallar" to kapali,
            "tamZaman" to KocumAlarmlar.tamZaman(c),
            "pil" to (Build.VERSION.SDK_INT < 23 || p.isIgnoringBatteryOptimizations(c.packageName)),
            "arkaPlanKisitli" to (Build.VERSION.SDK_INT >= 28 && (c.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isBackgroundRestricted),
            "tamEkran" to (Build.VERSION.SDK_INT < 34 || n.canUseFullScreenIntent()),
            "kova" to (if (Build.VERSION.SDK_INT >= 28) (c.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager).appStandbyBucket else 0),
            "rahatsizEtme" to (Build.VERSION.SDK_INT >= 23 && n.currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL),
            "flas" to (KocumAlarmlar.flasKamerasi(c) != null),
            "zilModu" to s.ringerMode,
            "alarmSesi" to s.getStreamVolume(AudioManager.STREAM_ALARM),
            "uretici" to Build.MANUFACTURER,
            "sus" to KocumAlarmlar.susBitis(c),
            "kayit" to KocumAlarmlar.kayitlar(c).toString()
        )
    }

    private fun ayarAc(c: Context, tur: String): Boolean {
        val paket = Uri.parse("package:" + c.packageName)
        val bilgi = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, paket)
        val i = when {
            tur == "bildirim" && Build.VERSION.SDK_INT >= 26 -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, c.packageName)
            tur == "tamZaman" && Build.VERSION.SDK_INT >= 31 -> Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, paket)
            tur == "tamEkran" && Build.VERSION.SDK_INT >= 34 -> Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, paket)
            tur == "pil" && Build.VERSION.SDK_INT >= 23 -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            tur == "ses" -> Intent(Settings.ACTION_SOUND_SETTINGS)
            else -> bilgi
        }
        for (x in listOf(i, bilgi)) {
            try {
                c.startActivity(x.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (t: Throwable) {
            }
        }
        return false
    }
}
''';
