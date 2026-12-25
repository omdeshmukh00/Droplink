package com.example.mobile_app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.media.MediaScannerConnection
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Size
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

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
                "getAppIconPath" -> {
                    val packageName = call.argument<String>("packageName")
                    val path = call.argument<String>("path")
                    generateAppIconFile(packageName, path, result)
                }
                "saveToDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val fileName = call.argument<String>("fileName")
                    val subDir = call.argument<String>("subDir") ?: "DropLink"
                    if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                        result.success(null)
                    } else {
                        backgroundExecutor.execute {
                            val saved = saveFileToPublicDownloads(sourcePath, fileName, subDir)
                            runOnUiThread { result.success(saved) }
                        }
                    }
                }
                "openFile" -> {
                    val path = call.argument<String>("path")
                    val contentUri = call.argument<String>("contentUri")
                    val opened = openDeviceFile(path, contentUri)
                    result.success(opened)
                }
                "deleteContentUri" -> {
                    val contentUri = call.argument<String>("contentUri")
                    var deleted = false
                    if (!contentUri.isNullOrBlank()) {
                        try {
                            deleted = contentResolver.delete(Uri.parse(contentUri), null, null) > 0
                        } catch (_: Exception) {}
                    }
                    result.success(deleted)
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
                    "packageName" to appInfo.packageName,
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

    private fun resolveMimeType(fileName: String): String {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        return when (ext) {
            "pdf" -> "application/pdf"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "bmp" -> "image/bmp"
            "svg" -> "image/svg+xml"
            "heic", "heif" -> "image/heic"
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "mov" -> "video/quicktime"
            "avi" -> "video/x-msvideo"
            "webm" -> "video/webm"
            "3gp" -> "video/3gpp"
            "mp3" -> "audio/mpeg"
            "wav" -> "audio/wav"
            "m4a" -> "audio/mp4"
            "ogg", "opus" -> "audio/ogg"
            "flac" -> "audio/flac"
            "aac" -> "audio/aac"
            "txt", "log", "md", "csv" -> "text/plain"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "xls" -> "application/vnd.ms-excel"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "ppt" -> "application/vnd.ms-powerpoint"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "zip" -> "application/zip"
            "rar" -> "application/vnd.rar"
            "7z" -> "application/x-7z-compressed"
            "apk" -> "application/vnd.android.package-archive"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream"
        }
    }

    private fun generateAppIconFile(
        packageName: String?,
        apkPath: String?,
        result: MethodChannel.Result
    ) {
        thumbnailExecutor.execute {
            try {
                val iconDir = File(cacheDir, "app_icons").apply {
                    if (!exists()) mkdirs()
                }
                val cacheInput = if (!packageName.isNullOrBlank()) {
                    "pkg_$packageName"
                } else if (!apkPath.isNullOrBlank()) {
                    val f = File(apkPath)
                    "apk_${apkPath}_${f.length()}_${f.lastModified()}"
                } else {
                    runOnUiThread { result.success(null) }
                    return@execute
                }

                val iconFile = File(iconDir, "${sha256Short(cacheInput)}.png")
                if (iconFile.exists() && iconFile.length() > 0) {
                    runOnUiThread { result.success(iconFile.absolutePath) }
                    return@execute
                }

                val pm = packageManager
                var drawable: Drawable? = null
                if (!packageName.isNullOrBlank()) {
                    try {
                        drawable = pm.getApplicationIcon(packageName)
                    } catch (_: Exception) {}
                }
                if (drawable == null && !apkPath.isNullOrBlank() && apkPath.lowercase().endsWith(".apk")) {
                    val file = File(apkPath)
                    if (file.exists()) {
                        val pkgInfo = pm.getPackageArchiveInfo(apkPath, 0)
                        val appInfo = pkgInfo?.applicationInfo
                        if (appInfo != null) {
                            appInfo.sourceDir = apkPath
                            appInfo.publicSourceDir = apkPath
                            drawable = appInfo.loadIcon(pm)
                        }
                    }
                }

                if (drawable == null) {
                    runOnUiThread { result.success(null) }
                    return@execute
                }

                val size = 96
                val bitmap = drawableToBitmap(drawable, size)
                FileOutputStream(iconFile).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 90, out)
                }
                bitmap.recycle()

                runOnUiThread { result.success(iconFile.absolutePath) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }
    }

    private fun drawableToBitmap(drawable: Drawable, targetSize: Int): Bitmap {
        if (drawable is BitmapDrawable && drawable.bitmap != null) {
            return Bitmap.createScaledBitmap(drawable.bitmap, targetSize, targetSize, true)
        }
        val bitmap = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, canvas.width, canvas.height)
        drawable.draw(canvas)
        return bitmap
    }

    private fun saveFileToPublicDownloads(
        sourcePath: String,
        fileName: String,
        subDir: String
    ): Map<String, String>? {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) return null

        val cleanSubDir = subDir.trim('/').ifBlank { "DropLink" }
        val mimeType = resolveMimeType(fileName)
        val isImage = mimeType.startsWith("image/")
        val isVideo = mimeType.startsWith("video/")
        val nowMs = System.currentTimeMillis()
        val nowSec = nowMs / 1000L

        val canDirectWritePublic = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager())

        // Fast & unified public Downloads write when direct storage access is permitted (< Q or MANAGE_EXTERNAL_STORAGE).
        // Scanning immediately via MediaScannerConnection indexes the exact file into Downloads AND Images/Video
        // with bucket_display_name = "DropLink" so File Manager and Gallery/Photos both update instantly without duplicates.
        if (canDirectWritePublic) {
            try {
                val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                val targetDir = File(downloadsDir, cleanSubDir).apply {
                    if (!exists()) mkdirs()
                }
                val destFile = resolveUniqueDestFile(targetDir, fileName)
                FileInputStream(sourceFile).use { input ->
                    FileOutputStream(destFile).use { output ->
                        input.copyTo(output)
                    }
                }
                destFile.setLastModified(nowMs)

                var scannedUri = scanAndNotifyMedia(destFile.absolutePath, mimeType, null)
                if ((isImage && scannedUri?.toString()?.contains("/images/") != true) ||
                    (isVideo && scannedUri?.toString()?.contains("/video/") != true)
                ) {
                    val galleryUri = insertMediaCopyToGallery(
                        sourceFile = destFile,
                        fileName = destFile.name,
                        mimeType = mimeType,
                        isImage = isImage,
                        nowMs = nowMs,
                        nowSec = nowSec
                    )
                    if (galleryUri != null) {
                        scannedUri = galleryUri
                    }
                }

                return mapOf(
                    "path" to destFile.absolutePath,
                    "contentUri" to (scannedUri?.toString() ?: ""),
                    "fileName" to destFile.name
                )
            } catch (_: Exception) {
                // Fall back to MediaStore scoped insert below
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/$cleanSubDir"
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType)
                    put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                    put(MediaStore.Downloads.DATE_ADDED, nowSec)
                    put(MediaStore.Downloads.DATE_MODIFIED, nowSec)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }

                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        FileInputStream(sourceFile).use { input ->
                            input.copyTo(out)
                        }
                    } ?: run {
                        contentResolver.delete(uri, null, null)
                        throw IllegalStateException("Failed to open MediaStore output stream")
                    }

                    val publishValues = ContentValues().apply {
                        put(MediaStore.Downloads.IS_PENDING, 0)
                        put(MediaStore.Downloads.DATE_MODIFIED, System.currentTimeMillis() / 1000L)
                    }
                    contentResolver.update(uri, publishValues, null, null)

                    var resolvedPath = ""
                    var actualName = fileName
                    contentResolver.query(
                        uri,
                        arrayOf(MediaStore.MediaColumns.DATA, MediaStore.MediaColumns.DISPLAY_NAME),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val dataIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                            val nameIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                            if (dataIdx >= 0 && !cursor.isNull(dataIdx)) {
                                resolvedPath = cursor.getString(dataIdx) ?: ""
                            }
                            if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                                actualName = cursor.getString(nameIdx) ?: fileName
                            }
                        }
                    }

                    if (resolvedPath.isBlank()) {
                        val fallbackPublic = File(
                            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                            "$cleanSubDir/$actualName"
                        )
                        if (fallbackPublic.exists()) {
                            resolvedPath = fallbackPublic.absolutePath
                        }
                    }

                    var scannedUri: Uri? = null
                    if (resolvedPath.isNotBlank()) {
                        try {
                            File(resolvedPath).setLastModified(nowMs)
                        } catch (_: Exception) {}
                        scannedUri = scanAndNotifyMedia(resolvedPath, mimeType, uri)
                    } else {
                        notifyAllMediaCollections(uri)
                    }

                    if (isImage || isVideo) {
                        val hasGalleryEntry = (isImage && scannedUri?.toString()?.contains("/images/") == true) ||
                            (isVideo && scannedUri?.toString()?.contains("/video/") == true)
                        if (!hasGalleryEntry) {
                            insertMediaCopyToGallery(
                                sourceFile = sourceFile,
                                fileName = actualName,
                                mimeType = mimeType,
                                isImage = isImage,
                                nowMs = nowMs,
                                nowSec = nowSec
                            )
                        }
                    }

                    return mapOf(
                        "path" to resolvedPath,
                        "contentUri" to uri.toString(),
                        "fileName" to actualName
                    )
                }
            } catch (_: Exception) {
                // Handled below
            }
        }

        return null
    }

    private fun resolveUniqueDestFile(targetDir: File, fileName: String): File {
        var destFile = File(targetDir, fileName)
        if (destFile.exists()) {
            val base = fileName.substringBeforeLast('.', fileName)
            val ext = fileName.substringAfterLast('.', "")
            val suffix = System.currentTimeMillis()
            val uniqueName = if (ext.isNotEmpty()) "${base}_$suffix.$ext" else "${base}_$suffix"
            destFile = File(targetDir, uniqueName)
        }
        return destFile
    }

    private fun scanAndNotifyMedia(path: String, mimeType: String, extraUri: Uri?): Uri? {
        var scannedUri: Uri? = null
        val latch = CountDownLatch(1)
        try {
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(path),
                arrayOf(mimeType)
            ) { _, uri ->
                scannedUri = uri
                latch.countDown()
            }
            latch.await(2000, TimeUnit.MILLISECONDS)
        } catch (_: Exception) {
            latch.countDown()
        }
        notifyAllMediaCollections(scannedUri ?: extraUri)
        return scannedUri
    }

    private fun notifyAllMediaCollections(itemUri: Uri?) {
        try {
            if (itemUri != null) {
                contentResolver.notifyChange(itemUri, null)
            }
            contentResolver.notifyChange(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, null)
            contentResolver.notifyChange(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, null)
            contentResolver.notifyChange(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, null)
            contentResolver.notifyChange(MediaStore.Files.getContentUri("external"), null)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                contentResolver.notifyChange(MediaStore.Downloads.EXTERNAL_CONTENT_URI, null)
            }
        } catch (_: Exception) {}
    }

    private fun insertMediaCopyToGallery(
        sourceFile: File,
        fileName: String,
        mimeType: String,
        isImage: Boolean,
        nowMs: Long,
        nowSec: Long
    ): Uri? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !sourceFile.exists()) return null
        return try {
            val collectionUri = if (isImage) {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            }
            val relDir = if (isImage) {
                "${Environment.DIRECTORY_PICTURES}/DropLink"
            } else {
                "${Environment.DIRECTORY_MOVIES}/DropLink"
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relDir)
                put(MediaStore.MediaColumns.DATE_ADDED, nowSec)
                put(MediaStore.MediaColumns.DATE_MODIFIED, nowSec)
                put(MediaStore.MediaColumns.DATE_TAKEN, nowMs)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collectionUri, values) ?: return null
            contentResolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            } ?: run {
                contentResolver.delete(uri, null, null)
                return null
            }
            val doneValues = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            contentResolver.update(uri, doneValues, null, null)
            notifyAllMediaCollections(uri)
            uri
        } catch (_: Exception) {
            null
        }
    }

    private fun openDeviceFile(path: String?, contentUriStr: String?): Map<String, Any> {
        return try {
            var targetUri: Uri? = null
            var effectiveName = path?.substringAfterLast('/') ?: "file"

            if (!path.isNullOrBlank()) {
                val file = File(path)
                if (file.exists()) {
                    try {
                        targetUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        effectiveName = file.name
                    } catch (_: Exception) {
                        // Fall back to contentUri if FileProvider cannot map this path
                    }
                }
            }

            if (targetUri == null && !contentUriStr.isNullOrBlank()) {
                targetUri = Uri.parse(contentUriStr)
            }

            if (targetUri == null) {
                return mapOf(
                    "opened" to false,
                    "message" to "File was not found on device storage."
                )
            }

            val detectedType = contentResolver.getType(targetUri)
            val resolvedType = if (!detectedType.isNullOrBlank() && detectedType != "application/octet-stream") {
                detectedType
            } else {
                resolveMimeType(effectiveName)
            }

            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(targetUri, resolvedType)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }

            try {
                startActivity(viewIntent)
                mapOf("opened" to true)
            } catch (_: ActivityNotFoundException) {
                val fallbackIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(targetUri, "*/*")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                try {
                    startActivity(Intent.createChooser(fallbackIntent, "Open file with"))
                    mapOf("opened" to true)
                } catch (_: ActivityNotFoundException) {
                    mapOf(
                        "opened" to false,
                        "message" to "No app installed to open this file type."
                    )
                }
            }
        } catch (e: Exception) {
            mapOf(
                "opened" to false,
                "message" to (e.message ?: "Unable to open file.")
            )
        }
    }
}
