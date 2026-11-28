package com.example.ferrodoc_app

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val WHATSAPP_CHANNEL = "ferrodoc/whatsapp_share"
        private const val WHATSAPP_PKG = "com.whatsapp"
        private const val WHATSAPP_BUSINESS_PKG = "com.whatsapp.w4b"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WHATSAPP_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openWhatsAppChat" -> {
                    val phone = call.argument<String>("phone") ?: ""
                    val message = call.argument<String>("message") ?: ""
                    result.success(openWhatsAppChat(phone, message))
                }

                "sendFileToWhatsApp" -> {
                    val phone = call.argument<String>("phone")
                    val filePath = call.argument<String>("filePath") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    val caption = call.argument<String>("caption") ?: ""
                    result.success(sendFileToWhatsApp(phone, filePath, mimeType, caption))
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun resolveWhatsAppPackage(): String? {
        val pm = packageManager
        for (pkg in listOf(WHATSAPP_PKG, WHATSAPP_BUSINESS_PKG)) {
            try {
                pm.getPackageInfo(pkg, PackageManager.GET_ACTIVITIES)
                return pkg
            } catch (_: PackageManager.NameNotFoundException) {
                // Continuar probando el siguiente paquete de WhatsApp
            }
        }
        return null
    }

    private fun openWhatsAppChat(phone: String, message: String): Boolean {
        val pkg = resolveWhatsAppPackage() ?: return false
        return try {
            val cleanPhone = phone.filter { it.isDigit() }
            val uri = Uri.parse(
                "https://api.whatsapp.com/send?phone=$cleanPhone&text=${Uri.encode(message)}",
            )
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                setPackage(pkg)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun sendFileToWhatsApp(
        phone: String?,
        filePath: String,
        mimeType: String,
        caption: String,
    ): Boolean {
        val pkg = resolveWhatsAppPackage() ?: return false
        val file = File(filePath)
        if (!file.exists()) return false

        return try {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.comprobante_provider",
                file,
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                setPackage(pkg)
                putExtra(Intent.EXTRA_STREAM, contentUri)
                if (caption.isNotEmpty()) {
                    putExtra(Intent.EXTRA_TEXT, caption)
                }
                val cleanPhone = phone?.filter { it.isDigit() } ?: ""
                if (cleanPhone.isNotEmpty()) {
                    putExtra("jid", "$cleanPhone@s.whatsapp.net")
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            grantUriPermission(pkg, contentUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }
}
