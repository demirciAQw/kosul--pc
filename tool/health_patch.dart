/// Uyku ve hareket (Health Connect) okuyucusu için Android yamaları.
///
/// `health` paketi yerine doğrudan Kotlin kanalı (`kocum/health`): yalnız
/// `androidx.health.connect:connect-client` (Apache-2.0) eklenir, pubspec'e paket girmez.
/// Salt OKUMA ve yalnız üç tür: uyku, adım, egzersiz (koçun plan için ihtiyacı kadar).
/// Health Connect'te STRES türü yoktur; stres ekran görüntüsünden okunur.
///
/// Fonksiyonlar saf ve idempotenttir; test/health_patch_test.dart ile denenir.
library;

const healthMarker = 'kocum-health';
const healthDependency = 'androidx.health.connect:connect-client:1.1.0';

/// connect-client'ın alt sınırı.
const healthMinSdk = 26;

const healthPermissions = <String>[
  'android.permission.health.READ_SLEEP',
  'android.permission.health.READ_STEPS',
  'android.permission.health.READ_EXERCISE',
];

/// app/build.gradle.kts: minSdk en az 26 ve bağımlılık.
String patchHealthKts(String s) {
  if (s.contains(healthMarker)) return s;
  final m = s.replaceFirstMapped(RegExp(r'minSdk\s*=\s*([^\n]+)'), (m) => 'minSdk = maxOf($healthMinSdk, ${m[1]!.trim()})');
  return '$m\n// $healthMarker: Health Connect okuyucu\ndependencies {\n    implementation("$healthDependency")\n}\n';
}

/// app/build.gradle (Groovy).
String patchHealthGroovy(String s) {
  if (s.contains(healthMarker)) return s;
  final m = s.replaceFirstMapped(
      RegExp(r'minSdk(?:Version)?\s*=?\s*([^\n]+)'), (m) => 'minSdkVersion Math.max($healthMinSdk, (${m[1]!.trim()}) as int)');
  return "$m\n// $healthMarker: Health Connect okuyucu\ndependencies {\n    implementation '$healthDependency'\n}\n";
}

/// AndroidManifest.xml: izinler, `<queries>`, izin gerekçesi. Gerekçe etkinliği yoksa sistem
/// izin ekranını HİÇ açmaz.
String patchHealthManifest(String m) {
  if (m.contains(healthMarker)) return m;
  final izinler = [for (final p in healthPermissions) '    <uses-permission android:name="$p"/>'].join('\n');
  var out = m.replaceFirst('<application', '<!-- $healthMarker -->\n$izinler\n    <application');

  // Android 13 ve altı: gerekçe MainActivity'de.
  out = out.replaceFirst('</activity>', '''
    <intent-filter>
                <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/>
            </intent-filter>
        </activity>''');

  // Android 14+: izin kullanımı ekranı.
  out = out.replaceFirst('</application>', '''
    <activity-alias
            android:name="ViewPermissionUsageActivity"
            android:exported="true"
            android:targetActivity=".MainActivity"
            android:permission="android.permission.START_VIEW_PERMISSION_USAGE">
            <intent-filter>
                <action android:name="android.intent.action.VIEW_PERMISSION_USAGE"/>
                <category android:name="android.intent.category.HEALTH_PERMISSIONS"/>
            </intent-filter>
        </activity-alias>
    </application>''');

  const paketler = '        <package android:name="com.google.android.apps.healthdata"/>\n'
      '        <package android:name="com.huawei.health"/>\n';
  return out.contains('<queries>')
      ? out.replaceFirst('<queries>', '<queries>\n${paketler.trimRight()}')
      : out.replaceFirst('</manifest>', '    <queries>\n$paketler    </queries>\n</manifest>');
}

const healthRegisterCall = 'flutterEngine.plugins.add(KocumHealthPlugin())';

/// MainActivity'ye kayıt satırı (`super.configureFlutterEngine` sonrasına).
String patchHealthMainActivity(String source) {
  if (source.contains(healthRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$healthRegisterCall',
  );
}

/// Kanal ve izin akışı. Dart `'''` dizgesi: Kotlin dizge şablonu (dolar işareti) KULLANILMAZ.
///
/// İzin: Android 14 ve sonrasında sağlık izinleri normal çalışma anı iznidir ve
/// `requestPermissions` ile istenir. connect-client'ın kendi sözleşmesi orada yalnız
/// ComponentActivity ile çalışır (FlutterActivity değil). Daha eskide Health Connect
/// uygulamasının izin ekranı açılır.
String healthKotlin(String package) => '''
package $package

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import kotlin.reflect.KClass
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/// Koçum: Health Connect SALT OKUMA köprüsü (kanal "kocum/health").
class KocumHealthPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener, PluginRegistry.RequestPermissionsResultListener {
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var bekleyen: MethodChannel.Result? = null
    private var ctx: Context? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val kod = 7411

    private val turler: Map<String, KClass<out Record>> = linkedMapOf(
        "uyku" to SleepSessionRecord::class,
        "adim" to StepsRecord::class,
        "egzersiz" to ExerciseSessionRecord::class,
    )

    private fun izinAdi(tur: String): String? = turler[tur]?.let { HealthPermission.getReadPermission(it) }

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/health").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        activity = b.activity
        binding = b
        b.addActivityResultListener(this)
        b.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() { onDetachedFromActivity() }
    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) { onAttachedToActivity(b) }
    override fun onDetachedFromActivity() {
        binding?.removeActivityResultListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        activity = null
        bekleyen?.error("etkinlik", "islem basarisiz", null)
        bekleyen = null
    }

    override fun onActivityResult(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != kod) return false
        izinBitti()
        return true
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray): Boolean {
        if (code != kod) return false
        izinBitti()
        return true
    }

    private fun izinBitti() {
        val r = bekleyen ?: return
        bekleyen = null
        scope.launch {
            try {
                r.success(durum())
            } catch (e: Exception) {
                r.error("durum", "islem basarisiz", null)
            }
        }
    }

    private suspend fun durum(): Map<String, Any?> {
        val c = ctx ?: return mapOf("hazirlik" to "yok")
        val st = HealthConnectClient.getSdkStatus(c)
        val hazirlik = when (st) {
            HealthConnectClient.SDK_AVAILABLE -> "hazir"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "kur"
            else -> "yok"
        }
        val verilen = ArrayList<String>()
        if (st == HealthConnectClient.SDK_AVAILABLE) {
            val var_ = HealthConnectClient.getOrCreate(c).permissionController.getGrantedPermissions()
            for (ad in turler.keys) if (var_.contains(izinAdi(ad))) verilen.add(ad)
        }
        return mapOf("hazirlik" to hazirlik, "izinler" to verilen)
    }

    private suspend fun <T : Record> hepsi(c: Context, cls: KClass<T>, bas: Instant, bit: Instant): List<T> {
        val client = HealthConnectClient.getOrCreate(c)
        val out = ArrayList<T>()
        var token: String? = null
        var sayfa = 0
        do {
            val r = client.readRecords(
                ReadRecordsRequest(
                    recordType = cls,
                    timeRangeFilter = TimeRangeFilter.between(bas, bit),
                    pageSize = 1000,
                    pageToken = token,
                )
            )
            out.addAll(r.records)
            token = r.pageToken
            sayfa++
        } while (token != null && sayfa < 10)
        return out
    }

    /// Uyunan dakika: evre varsa uyanık ve yatak dışı evreler hariç, yoksa kaydın süresi.
    private fun uykuDk(r: SleepSessionRecord): Long {
        val uyanik = setOf(
            SleepSessionRecord.STAGE_TYPE_AWAKE,
            SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED,
            SleepSessionRecord.STAGE_TYPE_OUT_OF_BED,
        )
        val ms = if (r.stages.isEmpty()) {
            r.endTime.toEpochMilli() - r.startTime.toEpochMilli()
        } else {
            r.stages.filter { it.stage !in uyanik }.sumOf { it.endTime.toEpochMilli() - it.startTime.toEpochMilli() }
        }
        return ms / 60000L
    }

    private fun egzersizAdi(t: Int): String = when (t) {
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING -> "yürüyüş"
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING, ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL -> "koşu"
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING, ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY -> "bisiklet"
        ExerciseSessionRecord.EXERCISE_TYPE_BADMINTON -> "badminton"
        ExerciseSessionRecord.EXERCISE_TYPE_BASKETBALL -> "basketbol"
        ExerciseSessionRecord.EXERCISE_TYPE_SOCCER -> "futbol"
        ExerciseSessionRecord.EXERCISE_TYPE_VOLLEYBALL -> "voleybol"
        ExerciseSessionRecord.EXERCISE_TYPE_TENNIS -> "tenis"
        ExerciseSessionRecord.EXERCISE_TYPE_TABLE_TENNIS -> "masa tenisi"
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL, ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER -> "yüzme"
        ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING, ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING -> "ağırlık"
        ExerciseSessionRecord.EXERCISE_TYPE_YOGA -> "yoga"
        ExerciseSessionRecord.EXERCISE_TYPE_HIKING -> "doğa yürüyüşü"
        else -> "egzersiz"
    }

    private suspend fun oku(c: Context, istenen: List<String>, basMs: Long, bitMs: Long): Map<String, Any?> {
        val bas = Instant.ofEpochMilli(basMs)
        val bit = Instant.ofEpochMilli(bitMs)
        val out = HashMap<String, Any?>()
        if ("uyku" in istenen) {
            out["uyku"] = hepsi(c, SleepSessionRecord::class, bas, bit).map {
                mapOf(
                    "bas" to it.startTime.toEpochMilli(), "bit" to it.endTime.toEpochMilli(),
                    "dk" to uykuDk(it), "paket" to it.metadata.dataOrigin.packageName,
                )
            }
        }
        if ("adim" in istenen) {
            val zone = ZoneId.systemDefault()
            // Toplama Health Connect'indir: telefon ve saat aynı adımı yazsa da iki kez sayılmaz.
            out["adim"] = HealthConnectClient.getOrCreate(c).aggregateGroupByPeriod(
                AggregateGroupByPeriodRequest(
                    metrics = setOf(StepsRecord.COUNT_TOTAL),
                    timeRangeFilter = TimeRangeFilter.between(
                        LocalDateTime.ofInstant(bas, zone).toLocalDate().atStartOfDay(), LocalDateTime.ofInstant(bit, zone)
                    ),
                    timeRangeSlicer = Period.ofDays(1),
                )
            ).mapNotNull { g ->
                val n = g.result[StepsRecord.COUNT_TOTAL]
                if (n == null) null else mapOf("gun" to g.startTime.toLocalDate().toString(), "n" to n)
            }
        }
        if ("egzersiz" in istenen) {
            out["egzersiz"] = hepsi(c, ExerciseSessionRecord::class, bas, bit).map {
                mapOf("bas" to it.startTime.toEpochMilli(), "bit" to it.endTime.toEpochMilli(), "tur" to egzersizAdi(it.exerciseType))
            }
        }
        return out
    }

    private fun ac(c: Context, vararg niyetler: Intent?): Boolean {
        for (i in niyetler) {
            if (i == null) continue
            try {
                c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (e: Exception) {
                continue
            }
        }
        return false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (c == null) {
            result.error("yok", "islem basarisiz", null)
            return
        }
        when (call.method) {
            "durum" -> scope.launch {
                try {
                    result.success(durum())
                } catch (e: Exception) {
                    result.error("durum", "islem basarisiz", null)
                }
            }
            "izinIste" -> {
                val a = activity
                val izinler = (call.argument<List<String>>("turler") ?: emptyList()).mapNotNull { izinAdi(it) }.toSet()
                if (a == null || bekleyen != null || izinler.isEmpty()) {
                    result.error("mesgul", "islem basarisiz", null)
                } else {
                    bekleyen = result
                    try {
                        if (Build.VERSION.SDK_INT >= 34) {
                            a.requestPermissions(izinler.toTypedArray(), kod)
                        } else {
                            a.startActivityForResult(
                                PermissionController.createRequestPermissionResultContract().createIntent(a, izinler), kod
                            )
                        }
                    } catch (e: Exception) {
                        bekleyen = null
                        result.error("izin", "islem basarisiz", null)
                    }
                }
            }
            "oku" -> {
                val bas = call.argument<Number>("bas")?.toLong()
                val bit = call.argument<Number>("bit")?.toLong()
                val istenen = call.argument<List<String>>("turler") ?: emptyList()
                if (bas == null || bit == null || bit <= bas) {
                    result.error("girdi", "islem basarisiz", null)
                } else {
                    scope.launch {
                        try {
                            result.success(oku(c, istenen, bas, bit))
                        } catch (e: Exception) {
                            result.error("okuma", "islem basarisiz", null)
                        }
                    }
                }
            }
            "izinAyari" -> result.success(
                if (Build.VERSION.SDK_INT >= 34) {
                    ac(
                        c,
                        Intent("android.health.connect.action.MANAGE_HEALTH_PERMISSIONS").putExtra(Intent.EXTRA_PACKAGE_NAME, c.packageName),
                        Intent("android.health.connect.action.HEALTH_HOME_SETTINGS"),
                    )
                } else {
                    ac(c, Intent("androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"))
                }
            )
            "magaza" -> result.success(ac(c, Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.google.android.apps.healthdata"))))
            "saatUygulamasi" -> result.success(ac(c, c.packageManager.getLaunchIntentForPackage("com.huawei.health")))
            else -> result.notImplemented()
        }
    }
}
''';
