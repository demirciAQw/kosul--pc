/// Ekran süresi (UsageStats) için Android yaması.
///
/// Kanal `kocum/ekran`: `izinVarMi`, `izinAc` (Ayarlar > Kullanım erişimi), `uygulamaBilgisi`
/// (Koçum'un uygulama bilgisi sayfası: kısıtlı ayarlar), `kullanim`
/// ({bas, bit} epoch ms → [{paket, ad, ms}]). Telefonun KENDİ kullanım kaydını okur;
/// arka planda servis çalışmaz, ağ yok. İzin (PACKAGE_USAGE_STATS) kullanıcı Ayarlar'dan
/// verir. Uygulama adları için tüm paketleri görme izni İSTENMEZ: yalnız simgesi olan
/// uygulamalar sorgulanır ([addLauncherQuery]); görünmeyenin paket adı döner. Yeni bağımlılık yok (platform API).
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

/// Manifest: ana ekranda simgesi olan uygulamaların adı okunabilsin (Android 11+ paket görünürlüğü).
String addLauncherQuery(String manifest) {
  const marker = '<!-- kocum-uygulama-adlari -->';
  if (manifest.contains(marker)) return manifest;
  const niyet = '        $marker\n'
      '        <intent>\n'
      '            <action android:name="android.intent.action.MAIN"/>\n'
      '            <category android:name="android.intent.category.LAUNCHER"/>\n'
      '        </intent>\n'
      '        <intent>\n'
      '            <action android:name="android.intent.action.MAIN"/>\n'
      '            <category android:name="android.intent.category.HOME"/>\n'
      '        </intent>';
  return manifest.contains('<queries>')
      ? manifest.replaceFirst('<queries>', '<queries>\n$niyet')
      : manifest.replaceFirst('</manifest>', '    <queries>\n$niyet\n    </queries>\n</manifest>');
}

/// Kotlin dosyası. Dart `'''` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
/// Olay türleri sayıyla: 1 ön plana geldi, 2 arka plana gitti, 23 durdu, 16 ekran kapandı,
/// 26 telefon kapandı. Bir uygulamanın birden çok ekranı olabilir: eski ekranın "durdu" olayı
/// yenisi açıldıktan SONRA gelir, bu yüzden süre ekran ekran izlenir ve son ekran kapanınca biter.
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
import android.os.Handler
import android.os.Looper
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
                    // Bir günün kaydı büyük olabilir: arayüzü bekletmeden okunur.
                    val ana = Handler(Looper.getMainLooper())
                    Thread {
                        val l = try {
                            kullanim(c, bas, bit)
                        } catch (e: Exception) {
                            null
                        }
                        ana.post { if (l == null) result.error("okuma", "islem basarisiz", null) else result.success(l) }
                    }.start()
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
        val ekranlar = HashMap<String, HashSet<String>>()
        // Arkaya gitmiş ama "durdu" olayı henüz gelmemiş ekranlar: o gecikmiş olay süre kapatmaz.
        val duracak = HashMap<String, Int>()
        val toplam = HashMap<String, Long>()
        // Pencereden önce açılmış ve hâlâ öndeki uygulama: ilk olayı "arkaya gitti"dir.
        val gorulen = HashSet<String>()
        var ilkKapanma = Long.MAX_VALUE
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val p = e.packageName ?: continue
            val ekran = e.className ?: p
            if (e.eventType == 2 && !gorulen.contains(p)) {
                ekle(toplam, p, bas, minOf(e.timeStamp, ilkKapanma), bas, bit)
            }
            if (e.eventType == 1 || e.eventType == 2) gorulen.add(p)
            if (e.eventType == 16 || e.eventType == 26) ilkKapanma = minOf(ilkKapanma, e.timeStamp)
            when (e.eventType) {
                1 -> {
                    ekranlar.getOrPut(p) { HashSet() }.add(ekran)
                    if (!acik.containsKey(p)) acik[p] = e.timeStamp
                }
                2, 23 -> {
                    val anahtar = p + "/" + ekran
                    val bekleyen = duracak[anahtar] ?: 0
                    if (e.eventType == 2) {
                        duracak[anahtar] = bekleyen + 1
                    } else if (bekleyen > 0) {
                        duracak[anahtar] = bekleyen - 1
                        continue
                    }
                    val s = ekranlar[p]
                    if (s != null && s.remove(ekran) && s.isEmpty()) {
                        val b = acik.remove(p)
                        if (b != null) ekle(toplam, p, b, e.timeStamp, bas, bit)
                    }
                }
                16, 26 -> {
                    for (k in acik.keys.toList()) ekle(toplam, k, acik[k] ?: continue, e.timeStamp, bas, bit)
                    acik.clear()
                    ekranlar.clear()
                }
            }
        }
        val simdi = System.currentTimeMillis()
        for (k in acik.keys.toList()) ekle(toplam, k, acik[k] ?: continue, simdi, bas, bit)
        val pm = c.packageManager
        val ben = c.packageName
        val anaEkran = pm.resolveActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0)?.activityInfo?.packageName
        val out = ArrayList<Map<String, Any>>()
        for (k in toplam.keys) {
            val ms = toplam[k] ?: 0L
            if (ms < 30000L || k == ben || k == anaEkran) continue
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
