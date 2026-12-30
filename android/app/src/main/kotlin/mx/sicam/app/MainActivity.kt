package mx.sicam.app

import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sicam/whatsapp")
            .setMethodCallHandler { llamada, respuesta ->
                respuesta.success(
                    enviarPorWhatsApp(llamada.argument("nombre")!!, llamada.argument("pdf")!!)
                )
            }
    }

    /** Falso si no está instalado. Con WhatsApp y WhatsApp Business, deja elegir. */
    private fun enviarPorWhatsApp(nombre: String, pdf: ByteArray): Boolean {
        // La carpeta que share_plus ya puede prestar a otras apps, y que limpia al compartir.
        val archivo = File(cacheDir, "share_plus/$nombre")
        archivo.parentFile!!.mkdirs()
        archivo.writeBytes(pdf)
        val uri = FileProvider.getUriForFile(this, "$packageName.flutter.share_provider", archivo)
        val envios = listOf("com.whatsapp", "com.whatsapp.w4b").map {
            Intent(Intent.ACTION_SEND).setPackage(it).setType("application/pdf")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .apply { clipData = ClipData.newRawUri(null, uri) }
        }.filter { it.resolveActivity(packageManager) != null }
        if (envios.isEmpty()) return false
        startActivity(
            if (envios.size == 1) envios[0]
            else Intent.createChooser(envios[0], null)
                .putExtra(Intent.EXTRA_INITIAL_INTENTS, arrayOf(envios[1]))
        )
        return true
    }
}
