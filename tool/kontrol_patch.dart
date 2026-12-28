/// Uygulama kapalıyken düzenli kontrol için Android yaması.
///
/// Dart sıradaki kontrolün anını verir (kanal `kocum/kontrol`, `kur`). An gelince alarm bir iş
/// ([JobService], Android 12+ "expedited": pil tasarrufunda da hemen başlar ve ağa çıkabilir) başlatır.
/// Uygulama bellekteyse iş onun motorunda yapılır; değilse ekransız bir Flutter motoru
/// `kocKontrolGirisi` (lib/main.dart) ile açılır, işi bitince kapanır. Sürekli çalışan servis yoktur.
///
/// Dart her kontrolde sonrakini kurar. Kontrol çökerse zincir kopmasın diye iş başlamadan bir saat
/// sonrasına yedek alarm konur; telefon yeniden başlayınca, saat değişince ve uygulama güncellenince
/// alarm yeniden kurulur. Güncellemeden sonra uygulama bir kez açılana kadar kontrol çalışmaz:
/// veritabanı göçünü ekransız motor yapmasın.
///
/// Fonksiyonlar saf ve idempotenttir; test/kontrol_patch_test.dart ile denenir. _patchAlarm ve
/// _patchNobet'ten SONRA (KocumAlarmlar.tamZaman ve öbür kanalları kullanır).
library;

const kontrolRegisterCall = 'flutterEngine.plugins.add(KocumKontrolPlugin(false))';

String patchKontrolMainActivity(String source) {
  if (source.contains(kontrolRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$kontrolRegisterCall',
  );
}

String patchKontrolManifest(String manifest) {
  if (manifest.contains('KocumKontrolIsi')) return manifest;
  return manifest.replaceFirst('</application>', '''
        <service android:exported="false" android:name=".KocumKontrolIsi" android:permission="android.permission.BIND_JOB_SERVICE" />
        <receiver android:exported="false" android:name=".KocumKontrolAlici">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
            </intent-filter>
        </receiver>
    </application>''');
}

/// Kotlin dosyası. Dart `\'\'\'` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
String kontrolKotlin(String package) => '''
package $package

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Koçum: uygulama kapalıyken kontrol (tool/kontrol_patch.dart).
object KocumKontrol {
    const val ETIKET = "KocumKontrol"
    const val VAKIT = "kocum.kontrol.VAKIT"
    private const val IS_NO = 5701
    private const val YEDEK_MS = 60 * 60 * 1000L

    private fun depo(c: Context) = c.getSharedPreferences("kocum_kontrol", Context.MODE_PRIVATE)

    private fun surum(c: Context): Long = try {
        val p = c.packageManager.getPackageInfo(c.packageName, 0)
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()
    } catch (t: Throwable) {
        -1L
    }

    /// Uygulama bu sürümle en az bir kez açıldı mı.
    fun surumTamam(c: Context): Boolean = depo(c).getLong("surum", -2L) == surum(c)

    /// 0: kontrol yok.
    fun sonraki(c: Context): Long = depo(c).getLong("sonraki", 0L)

    fun yaz(c: Context, z: Long) {
        depo(c).edit().putLong("sonraki", z).putLong("surum", surum(c)).apply()
        alarm(c, z)
    }

    private fun niyet(c: Context): PendingIntent =
        PendingIntent.getBroadcast(c, 0, Intent(c, KocumKontrolAlici::class.java).setAction(VAKIT), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun alarm(c: Context, z: Long) {
        val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = niyet(c)
        if (z <= 0L) {
            m.cancel(pi)
            return
        }
        depo(c).edit().putLong("kurulan", z).apply()
        try {
            if (KocumAlarmlar.tamZaman(c)) m.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
            else m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
        } catch (t: SecurityException) {
            m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, z, pi)
        }
    }

    /// Telefon açıldı: kaçan kontrol bir dakika sonra yapılır. Saat ya da saat dilimi değiştiyse kurulu an
    /// anlamını yitirmiştir: bir dakika sonra bakılır, sıradaki an yeniden hesaplanır.
    fun yenidenKur(c: Context, saatDegisti: Boolean) {
        val z = sonraki(c)
        val birazdan = System.currentTimeMillis() + 60000L
        if (z > 0L) alarm(c, if (saatDegisti) birazdan else maxOf(z, birazdan))
    }

    fun vakit(c: Context) {
        val z = sonraki(c)
        if (z <= 0L) return
        val simdi = System.currentTimeMillis()
        Log.i(ETIKET, "vakit gecikme_sn=" + ((simdi - depo(c).getLong("kurulan", simdi)) / 1000))
        alarm(c, simdi + YEDEK_MS)
        val js = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        val kim = ComponentName(c, KocumKontrolIsi::class.java)
        if (Build.VERSION.SDK_INT >= 31) {
            try {
                if (js.schedule(JobInfo.Builder(IS_NO, kim).setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return
            } catch (t: Throwable) {
            }
        }
        js.schedule(JobInfo.Builder(IS_NO, kim).setMinimumLatency(0L).build())
    }
}

class KocumKontrolAlici : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == KocumKontrol.VAKIT) KocumKontrol.vakit(c)
        else KocumKontrol.yenidenKur(c, i.action == Intent.ACTION_TIME_CHANGED || i.action == Intent.ACTION_TIMEZONE_CHANGED)
    }
}

class KocumKontrolIsi : JobService() {
    companion object {
        /// Ekransız motorla süren iş.
        var canli: KocumKontrolIsi? = null

        /// Koçun yazması bir dakikayı bulabilir; takılırsa bu sürede kesilir.
        private const val EN_COK_MS = 120000L
        private const val BIRAK_MS = 1500L
    }

    private val el = Handler(Looper.getMainLooper())
    private var is_: JobParameters? = null
    private var motor: FlutterEngine? = null
    private var eklenti: KocumKontrolPlugin? = null
    private var bas = 0L

    override fun onStartJob(p: JobParameters): Boolean {
        if (!KocumKontrol.surumTamam(this) || KocumKontrol.sonraki(this) <= 0L) return false
        if (is_ != null) return false
        is_ = p
        bas = System.currentTimeMillis()
        el.postDelayed({ bitir("süre doldu") }, EN_COK_MS)
        val arayuz = KocumKontrolPlugin.arayuz
        if (arayuz != null) {
            arayuz.kontrol { ne -> bitir(ne) }
            return true
        }
        try {
            baslat()
        } catch (t: Throwable) {
            bitir("motor açılamadı")
        }
        return true
    }

    private fun baslat() {
        val c = applicationContext
        val yukleyici = FlutterInjector.instance().flutterLoader()
        yukleyici.startInitialization(c)
        yukleyici.ensureInitializationComplete(c, null)
        // Paketlerin eklentileri kendiliğinden, bizim kanallarımız elle kaydolur.
        val m = FlutterEngine(c)
        motor = m
        canli = this
        val e = KocumKontrolPlugin(true)
        eklenti = e
        m.plugins.add(KocumSecurePlugin())
        m.plugins.add(KocumEkranPlugin())
        m.plugins.add(KocumAlarmPlugin())
        m.plugins.add(KocumNobetPlugin())
        m.plugins.add(e)
        m.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(yukleyici.findAppBundlePath(), "kocKontrolGirisi"))
    }

    fun bitir(ne: String) {
        val p = is_ ?: return
        is_ = null
        el.removeCallbacksAndMessages(null)
        Log.i(KocumKontrol.ETIKET, "bitti sure_ms=" + (System.currentTimeMillis() - bas) + " arayuz=" + (motor == null) + " ne=" + ne)
        birakildi()
        jobFinished(p, false)
    }

    private fun birakildi() {
        val m = motor
        motor = null
        eklenti = null
        if (canli === this) canli = null
        m?.destroy()
    }

    /// Arayüz açılıyor: ekransız motor veritabanını kapatır, sonra [sonra] çalışır.
    fun birak(sonra: () -> Unit) {
        var bir = false
        val tamam: () -> Unit = {
            if (!bir) {
                bir = true
                bitir("uygulama açıldı")
                sonra()
            }
        }
        el.postDelayed({ tamam() }, BIRAK_MS)
        eklenti?.dur { tamam() } ?: tamam()
    }

    override fun onStopJob(p: JobParameters): Boolean {
        Log.i(KocumKontrol.ETIKET, "android durdurdu")
        is_ = null
        el.removeCallbacksAndMessages(null)
        birakildi()
        // Bir saatlik yedek alarm zaten kurulu.
        return false
    }
}

/// Kanal "kocum/kontrol". [ekransiz]: kontrolün kendi motoru.
class KocumKontrolPlugin(private val ekransiz: Boolean) : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        /// Uygulamanın kendi motoru (açık ya da arkada).
        var arayuz: KocumKontrolPlugin? = null
    }

    private var channel: MethodChannel? = null
    private var ctx: Context? = null

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/kontrol").also { it.setMethodCallHandler(this) }
        if (!ekransiz) arayuz = this
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
        if (arayuz === this) arayuz = null
    }

    private fun cagir(ad: String, sonra: (Any?) -> Unit) {
        val k = channel
        if (k == null) {
            sonra(null)
            return
        }
        k.invokeMethod(ad, null, object : MethodChannel.Result {
            override fun success(r: Any?) = sonra(r)
            override fun error(kod: String, m: String?, d: Any?) = sonra("hata")
            override fun notImplemented() = sonra("hazır değil")
        })
    }

    fun kontrol(sonra: (String) -> Unit) = cagir("kontrol") { r -> sonra(r?.toString() ?: "hazır değil") }

    fun dur(sonra: () -> Unit) = cagir("dur") { sonra() }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (c == null) {
            result.error("yok", "Uygulama hazır değil", null)
            return
        }
        when (call.method) {
            "kur" -> {
                KocumKontrol.yaz(c, call.argument<Number>("sonraki")?.toLong() ?: 0L)
                result.success(null)
            }
            "arayuzBasliyor" -> {
                val s = KocumKontrolIsi.canli
                if (s == null) result.success(null) else s.birak { result.success(null) }
            }
            "bitti" -> {
                result.success(null)
                val ne = call.argument<String>("ne") ?: ""
                Handler(Looper.getMainLooper()).post { KocumKontrolIsi.canli?.bitir(ne) }
            }
            else -> result.notImplemented()
        }
    }
}
''';
