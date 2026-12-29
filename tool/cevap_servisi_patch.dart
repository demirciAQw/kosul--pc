/// Koç cevap yazarken uygulamadan çıkılınca süreci ayakta tutan KISA ön plan servisi.
///
/// Neden: Android arka plana giden uygulamayı kısa sürede dondurur ve ağını keser; akan yanıt
/// kopar. Servis yalnız bir cevap beklenirken VE uygulama arkadayken çalışır, cevap bitince ya da
/// öne dönünce kapanır. Tür `shortService`: Android 14+ en çok yaklaşık 3 dakika izin verir, sonra
/// `onTimeout` ile kapanır (yarıda kalan cevap uygulama açılınca sürer). Sürekli çalışan bir iş
/// değildir: oturum kronometresinin "arka planda servis yok" kararı geçerlidir.
///
/// Kanal `kocum/cevap`: `basla`, `bitir`; ayrıca `baglanti` (kaynak adresini tarayıcıda açar). Kod servis çalıştırmaz, yalnız süreci canlı tutar.
/// Yeni bağımlılık yok (platform API). Fonksiyonlar saf ve idempotenttir;
/// test/cevap_servisi_patch_test.dart ile denenir.
library;

const cevapRegisterCall = 'flutterEngine.plugins.add(KocumCevapPlugin())';
const _izin = '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>';

String patchCevapMainActivity(String source) {
  if (source.contains(cevapRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$cevapRegisterCall',
  );
}

/// Manifest: ön plan servisi izni ve servis kaydı (dışa kapalı).
String addCevapServisi(String manifest) {
  var s = manifest;
  if (!s.contains('android.permission.FOREGROUND_SERVICE"')) {
    s = s.replaceFirst('<application', '$_izin\n    <application');
  }
  if (!s.contains('KocumCevapServisi')) {
    s = s.replaceFirst('</application>', '''
        <service android:exported="false" android:foregroundServiceType="shortService" android:name=".KocumCevapServisi" />
    </application>''');
  }
  return s;
}

/// Kotlin dosyası. Dart `\'\'\'` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
String cevapKotlin(String package) => '''
package $package

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Koçum: koç cevap yazarken süreci ayakta tutan kısa servis (tool/cevap_servisi_patch.dart).
class KocumCevapServisi : Service() {
    companion object {
        /// Servis isteniyor mu. Başlatma ile kapatma yarışırsa onStartCommand buna bakar.
        @Volatile
        var isteniyor = false

        @Volatile
        var canli: KocumCevapServisi? = null
        private const val KANAL = "kocum_koc_cevap"
        private const val NO = 5300
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        canli = this
        // startForegroundService sonrasında HER durumda çağrılmalı; yoksa Android süreci düşürür.
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NO, bildirim(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE)
        } else {
            startForeground(NO, bildirim())
        }
        if (!isteniyor) kapat()
        return START_NOT_STICKY
    }

    /// Kısa servis süresi doldu (Android 14+): hemen kapanmazsa uygulama "yanıt vermiyor" olur.
    override fun onTimeout(startId: Int) {
        kapat()
    }

    /// Uygulama listeden kaydırılıp kapatıldı: cevabı işleyen kod da kapandı, servis kalmasın.
    override fun onTaskRemoved(rootIntent: Intent?) {
        kapat()
    }

    override fun onDestroy() {
        canli = null
        super.onDestroy()
    }

    fun kapat() {
        isteniyor = false
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
    }

    private fun bildirim(): Notification {
        val b = if (Build.VERSION.SDK_INT >= 26) {
            val m = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            m.createNotificationChannel(NotificationChannel(KANAL, "Koç cevap yazarken", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, KANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val ac = packageManager.getLaunchIntentForPackage(packageName)
        if (ac != null) {
            b.setContentIntent(PendingIntent.getActivity(this, 0, ac, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        }
        return b.setSmallIcon(R.drawable.ic_bildirim)
            .setColor(0xFF1A73E8.toInt())
            .setContentTitle("Koç cevap yazıyor")
            .setOngoing(true)
            .build()
    }
}

/// Kanal "kocum/cevap".
class KocumCevapPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var ctx: Context? = null

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/cevap").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
        KocumCevapServisi.canli?.kapat()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        when (call.method) {
            "basla" -> {
                if (c == null) {
                    result.success(false)
                    return
                }
                try {
                    KocumCevapServisi.isteniyor = true
                    val i = Intent(c, KocumCevapServisi::class.java)
                    if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
                    result.success(true)
                } catch (t: Throwable) {
                    // Android izin vermedi: cevap yarıda kalırsa uygulama açılınca sürer.
                    KocumCevapServisi.isteniyor = false
                    result.success(false)
                }
            }
            "bitir" -> {
                KocumCevapServisi.isteniyor = false
                KocumCevapServisi.canli?.kapat()
                result.success(null)
            }
            "baglanti" -> {
                val u = (call.arguments as? String)?.let { Uri.parse(it) }
                if (c == null || u == null || (u.scheme != "https" && u.scheme != "http")) {
                    result.success(false)
                    return
                }
                try {
                    c.startActivity(Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (t: Throwable) {
                    result.success(false)
                }
            }
            else -> result.notImplemented()
        }
    }
}
''';
