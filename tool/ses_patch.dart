/// Sesle yazma ve sesli sohbet: telefonun KENDİ konuşma tanıması (SpeechRecognizer) ve kendi sesi
/// (TextToSpeech). Yeni paket, sunucu ve ücret yok. Çoğu telefonda ikisi de Google'ındır; ses tanıma için
/// oraya gidebilir (öğrenciye izin istenmeden önce söylenir). Koçum sesi kaydetmez, dosyaya yazmaz.
///
/// Kanal `kocum/ses`. Çağrılar: `durum`, `izinIste`, `dinle`, `bitir` (duyduğunu yaz), `birak` (at), `oku`,
/// `sus`, `ekran` (açık kalsın), `ayar` (`ses` | `uygulama`). Olaylar `olay` ile döner:
/// `hazir`, `kismi`, `son`, `hata`, `seviye`, `okundu`, `okunamadi`.
/// Mikrofon yalnız uygulama öndeyken ve öğrenci düğmeye basınca açılır; arkaya gidince Dart tarafı bırakır.
///
/// Fonksiyonlar saf ve idempotenttir; test/ses_patch_test.dart ile denenir.
library;

const sesRegisterCall = 'flutterEngine.plugins.add(KocumSesPlugin())';

String patchSesMainActivity(String source) {
  if (source.contains(sesRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$sesRegisterCall',
  );
}

/// Mikrofon izni ve ses tanıma hizmetinin görünmesi (Android 11+).
String patchSesManifest(String manifest) {
  var s = manifest;
  if (!s.contains('android.permission.RECORD_AUDIO"')) {
    s = s.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
          '    <uses-feature android:name="android.hardware.microphone" android:required="false"/>\n    <application',
    );
  }
  const sorgu = '        <intent>\n            <action android:name="android.speech.RecognitionService"/>\n        </intent>';
  if (!s.contains('android.speech.RecognitionService')) {
    s = s.contains('<queries>')
        ? s.replaceFirst('<queries>', '<queries>\n$sorgu')
        : s.replaceFirst('</manifest>', '    <queries>\n$sorgu\n    </queries>\n</manifest>');
  }
  return s;
}

/// Kotlin dosyası (dolar işareti kullanılmaz).
String sesKotlin(String package) => '''
package $package

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.Locale

/// Koçum: konuşmayı yazıya çevirir ve cevabı okur (tool/ses_patch.dart).
class KocumSesPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler, PluginRegistry.RequestPermissionsResultListener {
    private val izinNo = 7461
    private var channel: MethodChannel? = null
    private var ctx: Context? = null
    private var baglanti: ActivityPluginBinding? = null
    private var izinBekleyen: MethodChannel.Result? = null
    private val el = Handler(Looper.getMainLooper())

    private var taniyici: SpeechRecognizer? = null

    /// Her dinlemenin sırası: bırakılan dinlemenin geç gelen olayı yutulur.
    private var sira = 0

    private var tts: TextToSpeech? = null
    private var ttsHazir: Boolean? = null
    private val ttsBekleyen = ArrayList<(Boolean) -> Unit>()
    private var odak: AudioFocusRequest? = null

    private val activity: Activity?
        get() = baglanti?.activity

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/ses").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        birak()
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsHazir = null
        odagiBirak()
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        baglanti = b
        b.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivity() {
        baglanti?.removeRequestPermissionsResultListener(this)
        baglanti = null
        izinBekleyen?.success(false)
        izinBekleyen = null
    }

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = onAttachedToActivity(b)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    private fun izinVar(c: Context) = c.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(no: Int, izinler: Array<out String>, sonuc: IntArray): Boolean {
        if (no != izinNo) return false
        izinBekleyen?.success(sonuc.isNotEmpty() && sonuc[0] == PackageManager.PERMISSION_GRANTED)
        izinBekleyen = null
        return true
    }

    private fun olay(ad: String, vararg p: Pair<String, Any?>) {
        el.post { channel?.invokeMethod("olay", mapOf<String, Any?>("ad" to ad, *p)) }
    }

    /// Sesi yazıya çeviren hizmetin görünen adı ("Google").
    private fun hizmetAdi(c: Context): String? = try {
        val s = Settings.Secure.getString(c.contentResolver, "voice_recognition_service")
        val paket = if (s == null) null else ComponentName.unflattenFromString(s)?.packageName
        if (paket == null) null else c.packageManager.getApplicationLabel(c.packageManager.getApplicationInfo(paket, 0)).toString()
    } catch (t: Throwable) {
        null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (c == null) {
            result.success(null)
            return
        }
        when (call.method) {
            "durum" -> result.success(mapOf("tanima" to SpeechRecognizer.isRecognitionAvailable(c), "izin" to izinVar(c), "hizmet" to hizmetAdi(c)))
            "izinIste" -> {
                val a = activity
                if (izinVar(c)) {
                    result.success(true)
                } else if (a == null || izinBekleyen != null) {
                    result.success(false)
                } else {
                    izinBekleyen = result
                    a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), izinNo)
                }
            }
            "dinle" -> {
                dinle(c, call.argument<Int>("sessizlik") ?: 1500)
                result.success(sira)
            }
            "bitir" -> {
                try {
                    taniyici?.stopListening()
                } catch (t: Throwable) {
                }
                result.success(null)
            }
            "birak" -> {
                birak()
                result.success(null)
            }
            "oku" -> {
                val metin = call.argument<String>("metin") ?: ""
                val id = call.argument<String>("id") ?: ""
                sesiAc(c) { hazir ->
                    val t = tts
                    if (!hazir || t == null) {
                        olay("okunamadi", "id" to id, "neden" to "dil")
                    } else {
                        odagiAl(c)
                        if (t.speak(metin, TextToSpeech.QUEUE_ADD, null, id) != TextToSpeech.SUCCESS) olay("okunamadi", "id" to id, "neden" to "hata")
                    }
                }
                result.success(null)
            }
            "sus" -> {
                tts?.stop()
                odagiBirak()
                result.success(null)
            }
            "sesVar" -> sesiAc(c) { hazir -> result.success(hazir) }
            "ekran" -> {
                val w = activity?.window
                if (call.arguments == true) w?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else w?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                result.success(null)
            }
            "ayar" -> {
                val i = if (call.arguments == "ses") Intent("com.android.settings.TTS_SETTINGS") else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", c.packageName, null))
                try {
                    c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (t: Throwable) {
                    result.success(false)
                }
            }
            else -> result.notImplemented()
        }
    }

    // --- Dinleme ---

    private fun birak() {
        sira++
        val t = taniyici
        taniyici = null
        try {
            t?.cancel()
            t?.destroy()
        } catch (e: Throwable) {
        }
    }

    private fun dinle(c: Context, sessizlik: Int) {
        birak()
        val no = sira
        val t = try {
            SpeechRecognizer.createSpeechRecognizer(c)
        } catch (e: Throwable) {
            olay("hata", "no" to no, "kod" to -1)
            return
        }
        taniyici = t
        fun ilk(b: Bundle?): String = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull() ?: ""
        t.setRecognitionListener(object : RecognitionListener {
            private var sonSeviye = 0L

            override fun onReadyForSpeech(b: Bundle?) {
                if (no == sira) olay("hazir", "no" to no)
            }

            override fun onBeginningOfSpeech() {}

            override fun onRmsChanged(db: Float) {
                val simdi = android.os.SystemClock.uptimeMillis()
                if (no != sira || simdi - sonSeviye < 80) return
                sonSeviye = simdi
                olay("seviye", "no" to no, "db" to db.toDouble())
            }

            override fun onBufferReceived(b: ByteArray?) {}

            override fun onEndOfSpeech() {}

            override fun onError(kod: Int) {
                if (no == sira) olay("hata", "no" to no, "kod" to kod)
            }

            override fun onResults(b: Bundle?) {
                if (no == sira) olay("son", "no" to no, "metin" to ilk(b))
            }

            override fun onPartialResults(b: Bundle?) {
                if (no == sira) olay("kismi", "no" to no, "metin" to ilk(b))
            }

            override fun onEvent(tur: Int, b: Bundle?) {}
        })
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "tr-TR")
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "tr-TR")
            .putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, c.packageName)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            .putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, sessizlik.toLong())
            .putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, sessizlik.toLong())
        // Android 13+: noktalama ve büyük harf.
        if (Build.VERSION.SDK_INT >= 33) i.putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
        try {
            t.startListening(i)
        } catch (e: Throwable) {
            olay("hata", "no" to no, "kod" to -1)
        }
    }

    // --- Okuma ---

    /// Telefonun sesi bir kez açılır; Türkçe yoksa false.
    private fun sesiAc(c: Context, olunca: (Boolean) -> Unit) {
        // Türkçe ses sonradan indirilmiş olabilir: yoksa her seferinde yeniden bakılır.
        if (ttsHazir == true) {
            olunca(true)
            return
        }
        ttsBekleyen.add(olunca)
        if (ttsBekleyen.size > 1) return
        tts?.shutdown()
        tts = TextToSpeech(c) { durum ->
            el.post {
                val t = tts
                val dil = if (durum == TextToSpeech.SUCCESS && t != null) t.setLanguage(Locale("tr", "TR")) else TextToSpeech.LANG_NOT_SUPPORTED
                val hazir = dil >= TextToSpeech.LANG_AVAILABLE
                ttsHazir = hazir
                if (hazir && t != null) {
                    t.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANT).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(id: String?) {}

                        override fun onDone(id: String?) = olay("okundu", "id" to id)

                        @Deprecated("Deprecated in Java")
                        override fun onError(id: String?) = olay("okunamadi", "id" to id, "neden" to "hata")

                        override fun onError(id: String?, kod: Int) = olay("okunamadi", "id" to id, "neden" to "hata")
                    })
                }
                val l = ArrayList(ttsBekleyen)
                ttsBekleyen.clear()
                for (f in l) f(hazir)
            }
        }
    }

    /// Okurken çalan müzik kısılır.
    private fun odagiAl(c: Context) {
        if (Build.VERSION.SDK_INT < 26 || odak != null) return
        val r = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANT).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .build()
        (c.getSystemService(Context.AUDIO_SERVICE) as AudioManager).requestAudioFocus(r)
        odak = r
    }

    private fun odagiBirak() {
        val r = odak ?: return
        odak = null
        if (Build.VERSION.SDK_INT >= 26) (ctx?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager)?.abandonAudioFocusRequest(r)
    }
}
''';
