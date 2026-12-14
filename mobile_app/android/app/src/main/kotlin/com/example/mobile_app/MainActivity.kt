package com.example.mobile_app

import android.Manifest
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Size
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.mobile_app/device_files"
    private val permissionRequestCode = 1001
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val backgroundExecutor = Executors.newFixedThreadPool(2)
    private val thumbnailExecutor = Executors.newFixedThreadPool(2)
    private var deviceFilesChannel: MethodChannel? = null
    private val pendingShareIntents = mutableListOf<Intent>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isShareIntent(intent)) {
            pendingShareIntents.add(Intent(intent))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isShareIntent(intent)) {
            val channel = deviceFilesChannel
            if (channel == null) {
                pendingShareIntents.add(Intent(intent))
            } else {
                val copyIntent = Intent(intent)
                backgroundExecutor.execute {
                    val items = extractSharedFiles(copyIntent)
                    if (items.isNotEmpty()) {
                        runOnUiThread {
                            channel.invokeMethod("onSharedFiles", items)
                        }
                    }
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        deviceFilesChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        deviceFilesChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasStoragePermission" -> {
                    result.success(hasStoragePermission())
                }
                "requestStoragePermission" -> {
                    requestStoragePermission(result)
                }
                "getInstalledApps" -> {
                    backgroundExecutor.execute {
                        val apps = getInstalledUserApps()
                        runOnUiThread { result.success(apps) }
                    }
                }
                "getMediaThumbnailPath" -> {
                    val path = call.argument<String>("path")
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    if (path.isNullOrBlank()) {
                        result.success(null)
                    } else {
                        generateThumbnailFile(path, isVideo, result)
                    }
                }
                "getInitialSharedFiles" -> {
                    val intentsToProcess = pendingShareIntents.toList()
                    pendingShareIntents.clear()
                    if (intentsToProcess.isEmpty()) {
                        result.success(emptyList<Map<String, Any>>())
                    } else {
                        backgroundExecutor.execute {
                            val collected = mutableListOf<Map<String, Any>>()
                            for (shareIntent in intentsToProcess) {
                                collected.addAll(extractSharedFiles(shareIntent))
                            }
                            runOnUiThread { result.success(collected) }
                        }
                    }
                }
                "shareText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val subject = call.argument<String>("subject") ?: "DropLink Share"
                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_SUBJECT, subject)
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    startActivity(Intent.createChooser(sendIntent, "Share Transfer Link"))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isShareIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        return action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE
    }

    private fun extractSharedFiles(intent: Intent): List<Map<String, Any>> {
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (uri != null) uris.add(uri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list: ArrayList<Uri>? =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                    }
                if (list != null) uris.addAll(list)
            }
        }

        val sharedDir = File(cacheDir, "shared_incoming").apply {
            if (!exists()) mkdirs()
        }

        val items = mutableListOf<Map<String, Any>>()
        for (uri in uris) {
            val resolved = copyUriToCache(uri, sharedDir)
            if (resolved != null) {
                items.add(resolved)
            }
        }
        return items
    }

    private fun copyUriToCache(uri: Uri, targetDir: File): Map<String, Any>? {
        return try {
            var displayName = "shared_file_${System.currentTimeMillis()}"
            var reportedSize = -1L

            if (uri.scheme == "file" && uri.path != null) {
                val rawFile = File(uri.path!!)
                if (rawFile.exists()) {
                    return mapOf(
                        "name" to rawFile.name,
                        "path" to rawFile.absolutePath,
                        "size" to rawFile.length(),
                        "extension" to rawFile.extension.lowercase()
                    )
                }
            }

            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0) {
                        val rawName = cursor.getString(nameIdx)
                        if (!rawName.isNullOrBlank()) {
                            displayName = rawName
                        }
                    }
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        reportedSize = cursor.getLong(sizeIdx)
                    }
                }
            }

            val safeName = displayName.replace(Regex("[/\\\\:*?\"<>|\\x00]"), "_")
            val destFile = File(targetDir, "${System.currentTimeMillis()}_$safeName")

            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null

            val finalSize = if (destFile.exists()) destFile.length() else reportedSize.coerceAtLeast(0L)
            val ext = safeName.substringAfterLast('.', "").lowercase()

            mapOf(
                "name" to safeName,
                "path" to destFile.absolutePath,
                "size" to finalSize,
                "extension" to ext
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun hasStoragePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestStoragePermission(result: MethodChannel.Result) {
        if (hasStoragePermission()) {
            result.success(true)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } catch (_: Exception) {
                val intent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                startActivity(intent)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(
                        Manifest.permission.READ_MEDIA_IMAGES,
                        Manifest.permission.READ_MEDIA_VIDEO,
                        Manifest.permission.READ_MEDIA_AUDIO
                    ),
                    permissionRequestCode
                )
            }
            result.success(hasStoragePermission())
        } else {
            pendingPermissionResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                permissionRequestCode
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            pendingPermissionResult?.success(hasStoragePermission())
            pendingPermissionResult = null
        }
    }

    private fun getInstalledUserApps(): List<Map<String, Any>> {
        val pm = packageManager
        val apps = pm.getInstalledApplications(PackageManager.GET_META_DATA)
        val list = mutableListOf<Map<String, Any>>()

        for (appInfo in apps) {
            val isSystem = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            if (isSystem) continue

            val sourcePath = appInfo.sourceDir ?: continue
            val apkFile = File(sourcePath)
            if (!apkFile.exists()) continue

            val label = pm.getApplicationLabel(appInfo).toString().ifBlank { appInfo.packageName }
            list.add(
                mapOf(
                    "name" to "$label.apk",
                    "path" to sourcePath,
                    "size" to apkFile.length()
                )
            )
        }

        list.sortBy { (it["name"] as String).lowercase() }
        return list
    }

    @Suppress("DEPRECATION")
    private fun generateThumbnailFile(
        path: String,
        isVideo: Boolean,
        result: MethodChannel.Result
    ) {
        thumbnailExecutor.execute {
            try {
                val file = File(path)
                if (!file.exists()) {
                    runOnUiThread { result.success(null) }
                    return@execute
                }

                val thumbDir = File(cacheDir, "media_thumbs").apply {
                    if (!exists()) mkdirs()
                }
                val key = sha256Short("${path}_${file.length()}_${file.lastModified()}_${if (isVideo) "v" else "i"}")
                val thumbFile = File(thumbDir, "$key.jpg")

                if (thumbFile.exists() && thumbFile.length() > 0) {
                    runOnUiThread { result.success(thumbFile.absolutePath) }
                    return@execute
                }

                val bitmap: Bitmap? = if (isVideo) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        ThumbnailUtils.createVideoThumbnail(file, Size(240, 240), null)
                    } else {
                        ThumbnailUtils.createVideoThumbnail(
                            path,
                            MediaStore.Images.Thumbnails.MINI_KIND
                        )
                    }
                } else {
                    decodeSampledImage(path, 240, 240)
                }

                if (bitmap == null) {
                    runOnUiThread { result.success(null) }
                    return@execute
                }

                FileOutputStream(thumbFile).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 72, out)
                }
                bitmap.recycle()

                runOnUiThread { result.success(thumbFile.absolutePath) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }
    }

    private fun decodeSampledImage(path: String, reqWidth: Int, reqHeight: Int): Bitmap? {
        val options = BitmapFactory.Options().apply {
            inJustDecodeBounds = true
        }
        BitmapFactory.decodeFile(path, options)

        val height = options.outHeight
        val width = options.outWidth
        var inSampleSize = 1

        if (height > reqHeight || width > reqWidth) {
            val halfHeight = height / 2
            val halfWidth = width / 2
            while ((halfHeight / inSampleSize) >= reqHeight &&
                (halfWidth / inSampleSize) >= reqWidth
            ) {
                inSampleSize *= 2
            }
        }

        val decodeOptions = BitmapFactory.Options().apply {
            this.inSampleSize = inSampleSize
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        return BitmapFactory.decodeFile(path, decodeOptions)
    }

    private fun sha256Short(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(input.toByteArray())
        return bytes.take(12).joinToString("") { "%02x".format(it) }
    }
}
