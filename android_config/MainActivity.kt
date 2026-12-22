package __PACKAGE_NAME__

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.erfan.ennvoapp/media_saver"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            if (call.method == "saveMedia") {
                val filePath = call.argument<String>("filePath") ?: ""
                val fileName = call.argument<String>("fileName") ?: "Ennvo_${System.currentTimeMillis()}.jpg"
                val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                val isVideo = call.argument<Boolean>("isVideo") ?: false
                Thread {
                    try {
                        val src = File(filePath)
                        if (!src.exists() || src.length() == 0L) {
                            runOnUiThread { result.success(mapOf("ok" to false, "error" to "missing")) }
                            return@Thread
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val collection = if (isVideo) {
                                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                            } else {
                                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                            }
                            val relPath = if (isVideo) "Movies/Ennvo" else "Pictures/Ennvo"
                            val values = ContentValues().apply {
                                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                                put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                                put(MediaStore.MediaColumns.IS_PENDING, 1)
                            }
                            val uri = contentResolver.insert(collection, values)
                            if (uri == null) {
                                runOnUiThread { result.success(mapOf("ok" to false, "error" to "insert_null")) }
                                return@Thread
                            }
                            contentResolver.openOutputStream(uri)?.use { out ->
                                FileInputStream(src).use { inp -> inp.copyTo(out) }
                            }
                            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                            contentResolver.update(uri, done, null, null)
                            runOnUiThread { result.success(mapOf("ok" to true, "path" to uri.toString())) }
                        } else {
                            val base = Environment.getExternalStoragePublicDirectory(
                                if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                            )
                            val dir = File(base, "Ennvo")
                            if (!dir.exists()) dir.mkdirs()
                            val dst = File(dir, fileName)
                            FileInputStream(src).use { inp ->
                                FileOutputStream(dst).use { out -> inp.copyTo(out) }
                            }
                            MediaScannerConnection.scanFile(this, arrayOf(dst.absolutePath), arrayOf(mimeType), null)
                            runOnUiThread { result.success(mapOf("ok" to true, "path" to dst.absolutePath)) }
                        }
                    } catch (e: Exception) {
                        runOnUiThread { result.success(mapOf("ok" to false, "error" to (e.message ?: "error"))) }
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }
    }
}
