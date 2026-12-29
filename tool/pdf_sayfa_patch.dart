/// Tek bir PDF sayfasını PNG yapan küçük kanal (`kocum/pdf`, `sayfa`): koç bir PDF'teki soruyu deftere
/// eklerken sorunun yeri telefonda kesilir. `sayfaSayisi`, `sayfalar` (WebP, kutuya sığar) ve `ekran`
/// (uzun iş sürerken ekran kapanmasın) MEB kitaplarının okunması içindir. Android'in kendi PdfRenderer'ı kullanılır; yeni bağımlılık
/// ve izin yok. Fonksiyonlar saf ve idempotenttir; test/pdf_sayfa_patch_test.dart ile denenir.
library;

const pdfRegisterCall = 'flutterEngine.plugins.add(KocumPdfPlugin())';

String patchPdfMainActivity(String source) {
  if (source.contains(pdfRegisterCall)) return source;
  return source.replaceFirstMapped(
    RegExp(r'^([ \t]*)super\.configureFlutterEngine\(flutterEngine\)[ \t]*$', multiLine: true),
    (m) => '${m[0]}\n${m[1]}$pdfRegisterCall',
  );
}

/// Kotlin dosyası (dolar işareti kullanılmaz).
String pdfKotlin(String package) => '''
package $package

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.app.Activity
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/// Koçum: PDF sayfasını resme çevirir (tool/pdf_sayfa_patch.dart).
class KocumPdfPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var ekran: Activity? = null
    private var ctx: Context? = null

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "kocum/pdf").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ctx = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) { ekran = b.activity }
    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) { ekran = b.activity }
    override fun onDetachedFromActivityForConfigChanges() { ekran = null }
    override fun onDetachedFromActivity() { ekran = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        if (call.method == "ekran") {
            val w = ekran?.window
            if (call.argument<Boolean>("acik") == true) w?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else w?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            result.success(null)
            return
        }
        val yol = call.argument<String>("yol")
        if (c == null || yol == null) {
            result.notImplemented()
            return
        }
        val is_: () -> Any? = when (call.method) {
            "sayfa" -> { -> ciz(c, yol, call.argument<Int>("no") ?: 0, call.argument<Int>("genislik") ?: 2000) }
            "sayfaSayisi" -> { -> ac(yol) { it.pageCount } }
            "sayfalar" -> { -> sayfalar(yol, call.argument<Int>("bas") ?: 1, call.argument<Int>("son") ?: 0, call.argument<String>("klasor") ?: "", call.argument<Int>("en") ?: 1204, call.argument<Int>("boy") ?: 1708) }
            else -> { result.notImplemented(); return }
        }
        val ana = Handler(Looper.getMainLooper())
        Thread {
            val cikti = try { is_() } catch (e: Throwable) { null }
            ana.post { result.success(cikti) }
        }.start()
    }

    private fun <T> ac(yol: String, f: (PdfRenderer) -> T): T =
        ParcelFileDescriptor.open(File(yol), ParcelFileDescriptor.MODE_READ_ONLY).use { fd -> PdfRenderer(fd).use { f(it) } }

    /// 1'den baslayan [bas]..[son] sayfalari, oranini bozmadan [en] x [boy] kutusuna sigan WebP resimler.
    private fun sayfalar(yol: String, bas: Int, son: Int, klasor: String, en: Int, boy: Int): List<String> = ac(yol) { pdf ->
        val l = ArrayList<String>()
        for (no in bas..minOf(son, pdf.pageCount)) {
            pdf.openPage(no - 1).use { s ->
                val oran = minOf(en.toFloat() / s.width, boy.toFloat() / s.height)
                val b = Bitmap.createBitmap((s.width * oran).toInt().coerceIn(1, en), (s.height * oran).toInt().coerceIn(1, boy), Bitmap.Config.ARGB_8888)
                b.eraseColor(Color.WHITE)
                s.render(b, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val f = File(klasor, "s" + no + ".webp")
                @Suppress("DEPRECATION")
                val bicim = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
                FileOutputStream(f).use { b.compress(bicim, 70, it) }
                b.recycle()
                l.add(f.path)
            }
        }
        l
    }

    private fun ciz(c: Context, yol: String, no: Int, genislik: Int): String? {
        ParcelFileDescriptor.open(File(yol), ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { pdf ->
                if (no < 0 || no >= pdf.pageCount) return null
                pdf.openPage(no).use { s ->
                    val oran = genislik.toFloat() / s.width
                    val b = Bitmap.createBitmap(genislik, (s.height * oran).toInt().coerceIn(1, 6000), Bitmap.Config.ARGB_8888)
                    b.eraseColor(Color.WHITE)
                    s.render(b, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val f = File(c.cacheDir, "kocum_pdf_" + System.nanoTime() + ".png")
                    FileOutputStream(f).use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    b.recycle()
                    return f.path
                }
            }
        }
    }
}
''';
