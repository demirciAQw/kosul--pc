/// Ekran süresi (UsageStats) için Android yaması.
///
/// Kanal `kocum/ekran`: `izinVarMi`, `izinAc` (Ayarlar > Kullanım erişimi), `uygulamaBilgisi`
/// (Koçum'un uygulama bilgisi sayfası: kısıtlı ayarlar), `kullanim`
/// ({bas, bit} epoch ms → [{paket, ad, ms}]). Telefonun KENDİ kullanım kaydını okur;
/// arka planda servis çalışmaz, ağ yok. İzin (PACKAGE_USAGE_STATS) kullanıcı Ayarlar'dan
/// verir. Uygulama adları için tüm paketleri görme izni İSTENMEZ: görünmeyen uygulamanın
/// paket adı döner. Yeni bağımlılık yok (platform API).
///
/// Fonksiyonlar saf ve idempotenttir; test/ekran_suresi_patch_test.dart ile denenir.
/// MainActivity zinciri: `super.configureFlutterEngine` sonrasına tek satır
/// (tool/main_activity_patch.dart tabanından sonra).
library;

const ekranMarker = 'KocumEkranPlugin';
const ekranRegisterCall = 'flutterEngine.plugins.add(KocumEkranPlugin())';
const _izin = '<uses-permission android:name="android.permission.PACKAGE_USAGE_STATS" tools:ignore="ProtectedPermissions"/>';

String patchEkranMainActivity(String source) {
  if (source.contains(ekranRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$ekranRegisterCall',
  );
}

/// Manifest: kullanım erişimi izni (tools ad alanıyla).
String addUsageStatsPermission(String manifest) {
  if (manifest.contains('android.permission.PACKAGE_USAGE_STATS"')) return manifest;
  var s = manifest;
  if (!s.contains('xmlns:tools=')) {
    s = s.replaceFirst('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ');
  }
  return s.replaceFirst('<application', '$_izin\n    <application');
}

/// Kotlin dosyası. Dart `'''` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
/// Olay türleri sayıyla: 1 ön plana geldi, 2 arka plana gitti, 23 durdu, 16 ekran kapandı
/// (eski API düzeylerinde de derlensin diye sabit adları kullanılmaz).
String ekranKotlin(String package) => '''
package $package

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Koçum: telefonun kendi kullanım kaydından ön plan süreleri (kanal "kocum/ekran").
class KocumEkranPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var ctx: Context? = null

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/ekran").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
    }

    private fun izinVar(c: Context): Boolean {
        val ops = c.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= 29) {
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName)
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (c == null) {
            result.error("yok", "islem basarisiz", null)
            return
        }
        when (call.method) {
            "izinVarMi" -> result.success(izinVar(c))
            "izinAc" -> {
                try {
                    c.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "uygulamaBilgisi" -> {
                try {
                    val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", c.packageName, null))
                    c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "kullanim" -> {
                val bas = call.argument<Number>("bas")?.toLong()
                val bit = call.argument<Number>("bit")?.toLong()
                if (bas == null || bit == null || bit <= bas || bit - bas > 7L * 24 * 3600 * 1000) {
                    result.error("girdi", "islem basarisiz", null)
                } else if (!izinVar(c)) {
                    result.error("izin", "islem basarisiz", null)
                } else {
                    try {
                        result.success(kullanim(c, bas, bit))
                    } catch (e: Exception) {
                        result.error("okuma", "islem basarisiz", null)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun ekle(toplam: HashMap<String, Long>, p: String, s: Long, e: Long, bas: Long, bit: Long) {
        val a = maxOf(s, bas)
        val b = minOf(e, bit)
        if (b > a) toplam[p] = (toplam[p] ?: 0L) + (b - a)
    }

    private fun kullanim(c: Context, bas: Long, bit: Long): List<Map<String, Any>> {
        val usm = c.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        // Aralıktan önce açılmış uygulamayı yakalamak için üç saat geriden okunur.
        val events = usm.queryEvents(bas - 3L * 3600 * 1000, bit)
        val acik = HashMap<String, Long>()
        val toplam = HashMap<String, Long>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val p = e.packageName ?: continue
            when (e.eventType) {
                1 -> acik[p] = e.timeStamp
                2, 23 -> {
                    val s = acik.remove(p)
                    if (s != null) ekle(toplam, p, s, e.timeStamp, bas, bit)
                }
                16 -> {
                    for (k in acik.keys.toList()) ekle(toplam, k, acik[k] ?: continue, e.timeStamp, bas, bit)
                    acik.clear()
                }
            }
        }
        val simdi = System.currentTimeMillis()
        for (k in acik.keys.toList()) ekle(toplam, k, acik[k] ?: continue, simdi, bas, bit)
        val pm = c.packageManager
        val ben = c.packageName
        val out = ArrayList<Map<String, Any>>()
        for (k in toplam.keys) {
            val ms = toplam[k] ?: 0L
            if (ms < 30000L || k == ben) continue
            val ad = try {
                pm.getApplicationLabel(pm.getApplicationInfo(k, 0)).toString()
            } catch (x: Exception) {
                k
            }
            out.add(mapOf("paket" to k, "ad" to ad, "ms" to ms))
        }
        out.sortByDescending { (it["ms"] as Long) }
        return out
    }
}
''';
