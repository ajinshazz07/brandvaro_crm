package com.brandvaro.app

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

/**
 * Finds the phone's own call recordings (made by the Phone app's recorder) in
 * Android's media store, and copies one into the app cache for upload.
 * Reads only; never changes or deletes the phone's files.
 */
class CallRecordingsChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val context: Context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private var pendingPermission: MethodChannel.Result? = null

    private val audioFiles =
        if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO else Manifest.permission.READ_EXTERNAL_STORAGE

    /** "microphone" for app calls; anything else means the phone's audio files. */
    private fun permissionFor(kind: String?) =
        if (kind == "microphone") Manifest.permission.RECORD_AUDIO else audioFiles

    private fun granted(permission: String) = activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    /** Called by MainActivity with the answer to the system permission dialog. */
    fun onPermissionResult(requestCode: Int, results: IntArray) {
        if (requestCode != REQUEST_CODE) return
        pendingPermission?.success(results.isNotEmpty() && results[0] == PackageManager.PERMISSION_GRANTED)
        pendingPermission = null
    }

    init {
        MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
            if (call.method == "keepScreenOn") {
                val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.argument<Boolean>("on") == true) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "phoneInfo") {
                // The default Phone app decides where (and whether) call recordings are readable.
                val telecom = activity.getSystemService(Context.TELECOM_SERVICE) as? android.telecom.TelecomManager
                val dialer = telecom?.defaultDialerPackage ?: ""
                // Read-only: the dialer's version, for the pilot test report.
                val dialerVersion = try {
                    if (dialer.isEmpty()) "" else activity.packageManager.getPackageInfo(dialer, 0).versionName ?: ""
                } catch (e: android.content.pm.PackageManager.NameNotFoundException) {
                    ""
                }
                result.success(
                    mapOf(
                        "dialer" to dialer,
                        "maker" to Build.MANUFACTURER,
                        "model" to Build.MODEL,
                        "android" to Build.VERSION.RELEASE,
                        "sdk" to Build.VERSION.SDK_INT,
                        "dialerVersion" to dialerVersion,
                    )
                )
                return@setMethodCallHandler
            }
            if (call.method == "requestPermission") {
                val permission = permissionFor(call.argument<String>("kind"))
                when {
                    granted(permission) -> result.success(true)
                    pendingPermission != null -> result.error("busy", "Already asking.", null)
                    else -> {
                        pendingPermission = result
                        activity.requestPermissions(arrayOf(permission), REQUEST_CODE)
                    }
                }
                return@setMethodCallHandler
            }
            Thread {
                try {
                    val answer: Any? = when (call.method) {
                        "find" -> find(
                            (call.argument<Number>("fromMs") ?: 0).toLong(),
                            (call.argument<Number>("toMs") ?: 0).toLong(),
                        )
                        "copyToCache" -> copyToCache(call.argument<String>("uri") ?: "")
                        else -> {
                            main.post { result.notImplemented() }
                            return@Thread
                        }
                    }
                    main.post { result.success(answer) }
                } catch (e: SecurityException) {
                    main.post { result.error("permission", "No access to audio files.", null) }
                } catch (e: java.io.FileNotFoundException) {
                    main.post { result.error("not_found", "The recording is no longer on this phone.", null) }
                } catch (e: Exception) {
                    main.post { result.error("io", "The recording could not be read.", null) }
                }
            }.start()
        }
    }

    private fun find(fromMs: Long, toMs: Long): List<Map<String, Any?>> {
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val pathColumn =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) MediaStore.Audio.Media.RELATIVE_PATH
            else @Suppress("DEPRECATION") MediaStore.Audio.Media.DATA
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DISPLAY_NAME,
            pathColumn,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATE_ADDED,
        )
        // DATE_ADDED is in seconds.
        val selection = "${MediaStore.Audio.Media.DATE_ADDED} >= ? AND ${MediaStore.Audio.Media.DATE_ADDED} <= ?"
        val args = arrayOf((fromMs / 1000).toString(), (toMs / 1000 + 1).toString())
        val out = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(collection, projection, selection, args,
            "${MediaStore.Audio.Media.DATE_ADDED} DESC")?.use { c ->
            val id = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val name = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
            val path = c.getColumnIndexOrThrow(pathColumn)
            val size = c.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
            val duration = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val added = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            while (c.moveToNext() && out.size < 200) {
                out.add(mapOf(
                    "uri" to ContentUris.withAppendedId(collection, c.getLong(id)).toString(),
                    "name" to (c.getString(name) ?: ""),
                    "relativePath" to (c.getString(path) ?: ""),
                    "sizeBytes" to c.getLong(size),
                    "durationMs" to c.getLong(duration),
                    "addedMs" to c.getLong(added) * 1000,
                ))
            }
        }
        return out
    }

    private fun copyToCache(uri: String): String {
        val source = Uri.parse(uri)
        require(source.scheme == "content" && source.authority == MediaStore.AUTHORITY) { "Not a media file" }
        val ext = (context.contentResolver.getType(source) ?: "")
            .substringAfter('/', "").let { if (it.matches(Regex("[a-z0-9]{1,5}"))) it else "audio" }
        val dir = File(context.cacheDir, "recordings").apply { mkdirs() }
        val target = File(dir, "${UUID.randomUUID()}.$ext")
        context.contentResolver.openInputStream(source).use { input ->
            requireNotNull(input) { "Unreadable" }
            target.outputStream().use { input.copyTo(it) }
        }
        return target.absolutePath
    }

    companion object {
        const val NAME = "com.brandvaro.app/call_recordings"
        const val REQUEST_CODE = 4711
    }
}
