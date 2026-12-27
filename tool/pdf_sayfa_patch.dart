/// Tek bir PDF sayfasını PNG yapan küçük kanal (`kocum/pdf`, `sayfa`): koç bir PDF'teki soruyu deftere
/// eklerken sorunun yeri telefonda kesilir. Android'in kendi PdfRenderer'ı kullanılır; yeni bağımlılık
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
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/// Koçum: PDF sayfasını resme çevirir (tool/pdf_sayfa_patch.dart).
class KocumPdfPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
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

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val c = ctx
        val yol = call.argument<String>("yol")
        if (call.method != "sayfa" || c == null || yol == null) {
            result.notImplemented()
            return
        }
        val no = call.argument<Int>("no") ?: 0
        val genislik = call.argument<Int>("genislik") ?: 2000
        val ana = Handler(Looper.getMainLooper())
        Thread {
            val cikti = try { ciz(c, yol, no, genislik) } catch (e: Throwable) { null }
            ana.post { result.success(cikti) }
        }.start()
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
