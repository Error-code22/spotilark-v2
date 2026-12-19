package com.spotilark.app

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.RingtoneManager
import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.util.Size
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * MediaStore access for the library (M1 audio scan; M4 video scan + art) and
 * the audiofx equalizer stack (M6, `spotilark/equalizer`).
 *
 * All Android-specific scanning lives here, not in Dart (PLAN.md §2.7:
 * platform code only where unavoidable — a MediaStore scan cannot be done in
 * Dart). Dart talks to this through `spotilark/media_store`; the EQ talks
 * through `spotilark/equalizer`.
 */
class MainActivity : AudioServiceActivity() {

    private val channelName = "spotilark/media_store"
    private val eqChannelName = "spotilark/equalizer"
    private val systemChannelName = "spotilark/system"
    private val filesChannelName = "spotilark/files"
    private val identifyMicChannelName = "spotilark/identify_mic"
    private val downloadChannelName = "spotilark/download"
    private val connectHostChannelName = "spotilark/connectHost"
    private val updaterChannelName = "spotilark/updater"
    private val reqAudioPermission = 4242
    private val reqVideoPermission = 4243
    private val reqNotificationPermission = 4244
    private val reqExportText = 4245
    private val reqImportText = 4246
    private val reqPickCover = 4247
    private val reqRecordAudio = 4248
    private val reqPickFeedbackImage = 4249

    /** Held while a permission dialog is on screen, resolved in the callback. */
    private var pendingAudioResult: MethodChannel.Result? = null
    private var pendingVideoResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null

    /** One SAF operation at a time; its result/args are kept across the picker. */
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingExportText: String? = null

    /** Active mic capture, if any; released on [onDestroy]. One capture at a time. */
    private var identifyRecorder: AudioRecord? = null
    /** Result awaiting the RECORD_AUDIO dialog requested from [startIdentifyMic]. */
    private var identifyMicPermissionResult: MethodChannel.Result? = null

    // ── M6 audiofx stack — attached to just_audio's session id (from Dart) ──
    private var eq: Equalizer? = null
    private var bb: BassBoost? = null
    private var vz: Virtualizer? = null
    private var loudness: LoudnessEnhancer? = null
    private var eqSessionId: Int = -1

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAudioPermission" -> result.success(hasAudioPermission())
                    "requestAudioPermission" -> requestAudioPermission(result)
                    "scanAudio" -> scanAudio(result)
                    "hasVideoPermission" -> result.success(hasVideoPermission())
                    "requestVideoPermission" -> requestVideoPermission(result)
                    "scanVideo" -> scanVideo(result)
                    "albumArt" -> albumArt(result, (call.arguments as Number).toLong())
                    "videoThumb" -> videoThumb(result, (call.arguments as Number).toLong())
                    "updateAudioTags" -> {
                        updateAudioTags(call.arguments as Map<*, *>, result)
                    }
                    "setRingtone" -> {
                        setRingtone((call.arguments as Number).toLong(), result)
                    }
                    else -> result.notImplemented()
                }
            }

        // M8f — system integration (no plugin for two calls).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "isIgnoringBatteryOptimizations" ->
                            result.success(isIgnoringBatteryOptimizations())
                        "requestIgnoreBatteryOptimizations" ->
                            result.success(requestIgnoreBatteryOptimizations())
                        "notificationsGranted" -> result.success(notificationsGranted())
                        "requestNotifications" -> requestNotifications(result)
                        "openNotificationSettings" -> {
                            openNotificationSettings()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    result.error("system_error", t.message, null)
                }
            }

        // v7 — file/document pickers for backup + playlist covers. SAF keeps
        // the app free of broad-storage permissions: the user grants access
        // to exactly one URI, and we read/write only that URI.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, filesChannelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "exportText" -> exportText(call.arguments as Map<*, *>, result)
                        "importText" -> importText(result)
                        "pickImageCopy" -> pickImageCopy(result)
                        "pickFeedbackImageCopy" -> pickFeedbackImageCopy(result)
                        "openEmail" -> {
                            val args = call.arguments as Map<*, *>
                            openEmail(
                                args["to"] as? String ?: "",
                                args["subject"] as? String ?: "",
                                args["body"] as? String ?: ""
                            )
                            result.success(null)
                        }
                        "openUrl" -> {
                            openUrl(call.arguments as String)
                            result.success(null)
                        }
                        "shareText" -> {
                            val args = call.arguments as Map<*, *>
                            shareText(
                                args["subject"] as? String ?: "Spotilark",
                                args["text"] as? String ?: ""
                            )
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    pendingFileResult = null
                    pendingExportText = null
                    result.error("file_error", t.message, null)
                }
            }

        // M11 R2 — identify mic capture (spotilark/identify_mic): raw PCM16
        // mono 16 kHz, 10 s hard cap, permission granted at the tap. Dart adds
        // the WAV header; nothing is written to disk on the phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, identifyMicChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startIdentifyMic(result)
                    "isAvailable" -> result.success(isIdentifyMicAvailable())
                    else -> result.notImplemented()
                }
            }

        // M12 — Picture-in-Picture (spotilark/pip)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spotilark/pip")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enterPictureInPicture" -> {
                        result.success(enterPictureInPicture())
                    }
                    else -> result.notImplemented()
                }
            }

        // M12 — Mobile YouTube downloads (spotilark/download)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadChannelName)
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "startDownload" -> startDownloadService(call.arguments as Map<*, *>, result)
                        "cancelDownload" -> cancelDownloadService(result)
                        else -> result.notImplemented()
                    }
                }
                DownloadService.setMethodChannel(this@apply)
            }
        DownloadService.setFlutterEngine(flutterEngine)

        // Connect host foreground service (spotilark/connectHost)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, connectHostChannelName)
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "startConnectHost" -> startConnectHostService(result)
                        "stopConnectHost" -> stopConnectHostService(result)
                        else -> result.notImplemented()
                    }
                }
                ConnectHostService.setMethodChannel(this@apply)
            }
        ConnectHostService.setFlutterEngine(flutterEngine)

        // In-app updater: hand a downloaded APK to the system package installer
        // (through a FileProvider URI) and open the release page in a browser.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installApk" -> {
                            val args = call.arguments as? Map<*, *>
                            val path = args?.get("path") as? String
                            if (path.isNullOrBlank()) {
                                result.error(
                                    "missing_path",
                                    "No APK path supplied",
                                    null
                                )
                            } else {
                                result.success(installUpdateApk(path))
                            }
                        }
                        "openUrl" -> {
                            openUrl(call.arguments as String)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    result.error("updater_error", t.message, null)
                }
            }

        // M6 - audio effects. Every mutating call returns the FULL info map,
        // so Dart re-syncs from one authoritative read instead of replaying
        // its own optimistic state.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, eqChannelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "attach" -> {
                            attachEffects((call.arguments as Number).toInt())
                            result.success(effectInfo())
                        }
                        "setEnabled" -> {
                            eq?.enabled = call.arguments as Boolean
                            result.success(effectInfo())
                        }
                        "setLevels" -> {
                            val levels = (call.arguments as List<*>).map { (it as Number).toInt() }
                            val e = eq ?: throw IllegalStateException("not attached")
                            levels.forEachIndexed { i, mb ->
                                e.setBandLevel(i.toShort(), mb.toShort())
                            }
                            result.success(effectInfo())
                        }
                        "setPreset" -> {
                            val index = (call.arguments as Number).toInt()
                            val e = eq ?: throw IllegalStateException("not attached")
                            e.usePreset(index.toShort())
                            result.success(effectInfo())
                        }
                        "setBassBoost" -> {
                            // No Kotlin property: the getter is getRoundedStrength.
                            bb?.setStrength((call.arguments as Number).toInt().toShort())
                            result.success(effectInfo())
                        }
                        "setVirtualizer" -> {
                            vz?.setStrength((call.arguments as Number).toInt().toShort())
                            result.success(effectInfo())
                        }
                        "setPreamp" -> {
                            // setTargetGain(int mB) vs getTargetGain(): float —
                            // mismatched types, so no synthetic property either.
                            loudness?.setTargetGain((call.arguments as Number).toInt())
                            result.success(effectInfo())
                        }
                        "release" -> {
                            releaseEffects()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    result.error("eq_error", t.message, null)
                }
            }
    }

    // ── Permissions ────────────────────────────────────────────────────────

    private fun audioPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            Manifest.permission.READ_MEDIA_AUDIO
        else
            Manifest.permission.READ_EXTERNAL_STORAGE

    /** Videos are a separate permission on 13+; the same storage grant below 13. */
    private fun videoPermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            Manifest.permission.READ_MEDIA_VIDEO
        else
            Manifest.permission.READ_EXTERNAL_STORAGE

    private fun hasAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, audioPermission()) ==
            PackageManager.PERMISSION_GRANTED

    private fun hasVideoPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, videoPermission()) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestAudioPermission(result: MethodChannel.Result) {
        if (hasAudioPermission()) {
            result.success(true)
            return
        }
        // Only one permission request can be in flight at a time.
        if (pendingAudioResult != null) {
            result.error("BUSY", "A permission request is already in progress.", null)
            return
        }
        pendingAudioResult = result
        ActivityCompat.requestPermissions(this, arrayOf(audioPermission()), reqAudioPermission)
    }

    private fun requestVideoPermission(result: MethodChannel.Result) {
        if (hasVideoPermission()) {
            result.success(true)
            return
        }
        if (pendingVideoResult != null) {
            result.error("BUSY", "A permission request is already in progress.", null)
            return
        }
        pendingVideoResult = result
        ActivityCompat.requestPermissions(this, arrayOf(videoPermission()), reqVideoPermission)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        when (requestCode) {
            reqAudioPermission -> {
                pendingAudioResult?.success(granted)
                pendingAudioResult = null
                return
            }
            reqVideoPermission -> {
                pendingVideoResult?.success(granted)
                pendingVideoResult = null
                return
            }
            reqNotificationPermission -> {
                pendingNotificationResult?.success(granted)
                pendingNotificationResult = null
                return
            }
            reqRecordAudio -> {
                identifyMicPermissionResult?.let { res ->
                    if (granted) {
                        captureIdentifyMic(res)
                    } else {
                        res.error(
                            "permission",
                            "RECORD_AUDIO not granted — cannot capture audio.",
                            null,
                        )
                    }
                }
                identifyMicPermissionResult = null
                return
            }
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    // ── M11 R2: identify mic capture ───────────────────────────────────────

    private fun hasRecordAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    /** True when the device has a microphone and RECORD_AUDIO is granted. */
    private fun isIdentifyMicAvailable(): Boolean =
        packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) &&
            hasRecordAudioPermission()

    private fun startIdentifyMic(result: MethodChannel.Result) {
        // One capture at a time.
        if (identifyRecorder != null) {
            result.error("busy", "A capture is already in progress.", null)
            return
        }
        if (identifyMicPermissionResult != null) {
            result.error("busy", "A permission request is already in progress.", null)
            return
        }
        if (!hasRecordAudioPermission()) {
            identifyMicPermissionResult = result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.RECORD_AUDIO),
                reqRecordAudio,
            )
            return
        }
        captureIdentifyMic(result)
    }

    /**
     * Captures PCM16 mono 16 kHz for up to 10 s on a worker thread and
     * completes [result] exactly once on the platform main thread. The platform
     * hard-cap is 10 s regardless of what Dart asks for. Never writes audio to
     * disk; [AudioRecord.stop]/[release] always run in `finally`.
     */
    private fun captureIdentifyMic(result: MethodChannel.Result) {
        val maxBytes = 16000 * 2 * 10 // 10 s of PCM16 mono
        var bufferSize = AudioRecord.getMinBufferSize(
            16000,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (bufferSize == AudioRecord.ERROR_BAD_VALUE ||
            bufferSize == AudioRecord.ERROR_INVALID_OPERATION
        ) {
            bufferSize = 4096
        }
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.MIC,
            16000,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            bufferSize,
        )
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            runOnUiThread {
                result.error("capture_failed", "AudioRecord could not initialize.", null)
            }
            return
        }
        identifyRecorder = recorder
        Thread {
            var bytes: ByteArray? = null
            try {
                recorder.startRecording()
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(bufferSize)
                var total = 0
                while (total < maxBytes) {
                    val read = recorder.read(buffer, 0, buffer.size)
                    if (read <= 0) break // end of stream or error
                    out.write(buffer, 0, read)
                    total += read
                }
                bytes = out.toByteArray()
            } catch (t: Throwable) {
                // Partial audio is not delivered on failure.
            } finally {
                identifyRecorder = null
                try { recorder.stop() } catch (_: Throwable) {}
                try { recorder.release() } catch (_: Throwable) {}
            }
            runOnUiThread {
                if (bytes == null) {
                    result.error("capture_failed", "Microphone capture failed.", null)
                } else {
                    result.success(bytes)
                }
            }
        }.start()
    }

    /** Stops and releases an in-flight capture, e.g. when the activity dies. */
    private fun releaseIdentifyRecorder() {
        identifyRecorder?.let { rec ->
            try { rec.stop() } catch (_: Throwable) {}
            try { rec.release() } catch (_: Throwable) {}
        }
        identifyRecorder = null
    }

    // ── M8f: system integration ────────────────────────────────────────────

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            ?: return false
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    /**
     * Opens the "ignore battery optimizations" dialog for this package
     * (PLAN.md §4 risk 1 — Android's Doze otherwise kills background audio).
     * Some OEMs/enterprise profiles remove that screen; fall back to the list
     * so the user can still reach it, and report false only if neither works.
     */
    private fun requestIgnoreBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isIgnoringBatteryOptimizations()) return true
        return try {
            startActivity(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                    .setData(Uri.parse("package:$packageName"))
            )
            true
        } catch (t: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (t2: Throwable) {
                false
            }
        }
    }

    /** POST_NOTIFICATIONS is a runtime permission only on Android 13+. */
    private fun notificationsGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (notificationsGranted()) {
            result.success(true)
            return
        }
        if (pendingNotificationResult != null) {
            result.error("BUSY", "A permission request is already in progress.", null)
            return
        }
        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            reqNotificationPermission
        )
    }

    private fun openNotificationSettings() {
        try {
            val intent =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                else
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName")
                    )
            startActivity(intent)
        } catch (_: Throwable) {
            // No settings deep link on this OEM — the row just stays as-is.
        }
    }

    // ── v7: Storage Access Framework (backup JSON + playlist covers) ───────

    private fun beginFileIntent(
        intent: Intent,
        requestCode: Int,
        result: MethodChannel.Result,
        exportText: String? = null
    ) {
        if (pendingFileResult != null) {
            result.error("BUSY", "A file picker is already open.", null)
            return
        }
        pendingFileResult = result
        pendingExportText = exportText
        try {
            startActivityForResult(intent, requestCode)
        } catch (t: Throwable) {
            pendingFileResult = null
            pendingExportText = null
            result.error("file_error", t.message, null)
        }
    }

    private fun exportText(args: Map<*, *>, result: MethodChannel.Result) {
        val name = (args["fileName"] as? String)?.takeIf { it.isNotBlank() }
            ?: "spotilark-backup.json"
        val text = args["text"] as? String ?: ""
        beginFileIntent(
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("application/json")
                .putExtra(Intent.EXTRA_TITLE, name),
            reqExportText,
            result,
            text
        )
    }

    private fun importText(result: MethodChannel.Result) {
        beginFileIntent(
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*")
                .putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("application/json", "text/plain")
                ),
            reqImportText,
            result
        )
    }

    private fun pickImageCopy(result: MethodChannel.Result) {
        beginFileIntent(
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("image/*"),
            reqPickCover,
            result
        )
    }

    private fun pickFeedbackImageCopy(result: MethodChannel.Result) {
        beginFileIntent(
            Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("image/*"),
            reqPickFeedbackImage,
            result
        )
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqExportText &&
            requestCode != reqImportText &&
            requestCode != reqPickCover &&
            requestCode != reqPickFeedbackImage
        ) return

        val result = pendingFileResult
        val exportText = pendingExportText
        pendingFileResult = null
        pendingExportText = null
        if (result == null) return

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(if (requestCode == reqExportText) false else null)
            return
        }

        when (requestCode) {
            reqExportText -> Thread {
                try {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        out.write((exportText ?: "").toByteArray(Charsets.UTF_8))
                    } ?: throw IllegalStateException("Cannot open output.")
                    runOnUiThread { result.success(true) }
                } catch (t: Throwable) {
                    runOnUiThread {
                        result.error("file_write", t.message, null)
                    }
                }
            }.start()

            reqImportText -> Thread {
                try {
                    val text = contentResolver.openInputStream(uri)?.use { input ->
                        input.bufferedReader(Charsets.UTF_8).readText()
                    }
                    runOnUiThread { result.success(text) }
                } catch (t: Throwable) {
                    runOnUiThread {
                        result.error("file_read", t.message, null)
                    }
                }
            }.start()

            reqPickCover, reqPickFeedbackImage -> Thread {
                try {
                    val mime = contentResolver.getType(uri) ?: "image/jpeg"
                    val ext = when {
                        mime.contains("png") -> "png"
                        mime.contains("webp") -> "webp"
                        mime.contains("gif") -> "gif"
                        else -> "jpg"
                    }
                    val isFeedback = requestCode == reqPickFeedbackImage
                    val folder = if (isFeedback) "feedback" else "covers"
                    val prefix = if (isFeedback) "feedback" else "cover"
                    val dir = File(filesDir, folder)
                    if (!dir.exists() && !dir.mkdirs()) {
                        throw IllegalStateException("Cannot create image folder.")
                    }
                    val file = File(
                        dir,
                        "${prefix}_${System.currentTimeMillis()}.$ext"
                    )
                    contentResolver.openInputStream(uri)?.use { input ->
                        file.outputStream().use { output -> input.copyTo(output) }
                    } ?: throw IllegalStateException("Cannot open image.")
                    runOnUiThread { result.success(file.absolutePath) }
                } catch (t: Throwable) {
                    runOnUiThread {
                        result.error("file_copy", t.message, null)
                    }
                }
            }.start()
        }
    }

    private fun openEmail(to: String, subject: String, body: String) {
        val intent = Intent(Intent.ACTION_SENDTO).apply {
            data = Uri.parse("mailto:$to")
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, body)
        }
        try {
            startActivity(intent)
        } catch (_: Throwable) {
            // No mail app — the Settings row's snackbar explains the fallback.
        }
    }

    private fun openUrl(url: String) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        } catch (_: Throwable) {
            // Best effort.
        }
    }

    // In-app updater: install the downloaded APK through the package installer.
    private fun installUpdateApk(path: String): String {
        val file = File(path)
        if (!file.exists()) {
            throw IllegalStateException("The downloaded APK is missing.")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            openUnknownSourcesSettings()
            return "permission"
        }
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.updates",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return "started"
    }

    private fun openUnknownSourcesSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName")
                    )
                )
                return
            } catch (_: Throwable) {
                // Some OEM builds hide the per-app screen; fall back below.
            }
        }
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                )
            )
        } catch (_: Throwable) {
            // No settings screen; the retry will surface the failure.
        }
    }

    private fun shareText(subject: String, text: String) {
        try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, subject)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            startActivity(Intent.createChooser(send, subject))
        } catch (_: Throwable) {
            // No share target — Settings offers Copy diagnostics as a fallback.
        }
    }

    /// Enters Picture-in-Picture mode if the device supports it (Android 8.0+).
    /// Returns true if PiP was entered, false otherwise.
    private fun enterPictureInPicture(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                enterPictureInPicture()
                true
            } catch (t: Throwable) {
                false
            }
        } else {
            false
        }
    }

    // ── Scan ───────────────────────────────────────────────────────────────

    /**
     * Queries MediaStore for every IS_MUSIC audio file and returns a list of
     * maps. Runs the query on a background thread — a big library (5k+ files)
     * would jank the platform main thread otherwise (PLAN.md §6b risk #5).
     * Includes conservative folder filtering to hide backup/project folders
     * that MediaStore mistakenly marks as music.
     */
    private fun scanAudio(result: MethodChannel.Result) {
        if (!hasAudioPermission()) {
            result.error("PERMISSION", "Audio permission not granted.", null)
            return
        }

        Thread {
            try {
                val rows = ArrayList<HashMap<String, Any?>>()

                val projection = arrayOf(
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.ALBUM_ID,
                    MediaStore.Audio.Media.DURATION,
                    MediaStore.Audio.Media.TRACK,
                    MediaStore.Audio.Media.YEAR,
                    MediaStore.Audio.Media.SIZE,
                    MediaStore.Audio.Media.DATE_ADDED,
                    MediaStore.Audio.Media.DATE_MODIFIED,
                    MediaStore.Audio.Media.MIME_TYPE,
                    MediaStore.Audio.Media.BITRATE,
                    MediaStore.Audio.Media.DATA
                )

                val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
                val sortOrder = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"

                contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    null,
                    sortOrder
                )?.use { cursor ->
                    val idxTitle = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                    val idxArtist = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                    val idxAlbum = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                    val idxAlbumId = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
                    val idxId = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                    val idxDuration = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                    val idxTrack = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TRACK)
                    val idxYear = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.YEAR)
                    val idxSize = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
                    val idxAdded = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
                    val idxModified = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_MODIFIED)
                    val idxMime = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
                    val idxBitrate = cursor.getColumnIndex(MediaStore.Audio.Media.BITRATE)
                    val idxPath = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)

                    while (cursor.moveToNext()) {
                        val path = if (idxPath >= 0 && !cursor.isNull(idxPath))
                            cursor.getString(idxPath) else null

                        val row = HashMap<String, Any?>()
                        row["id"] = cursor.getLong(idxId)
                        row["title"] = stringOrNull(cursor, idxTitle)
                        row["artist"] = stringOrNull(cursor, idxArtist)
                        row["album"] = stringOrNull(cursor, idxAlbum)
                        row["albumId"] = longOrNull(cursor, idxAlbumId)
                        // MediaStore reports 0 for unknown durations; treat as null so
                        // the Dart side can distinguish unknown from a real duration.
                        val dur = longOrNull(cursor, idxDuration)
                        row["durationMs"] = if (dur == 0L) null else dur
                        row["trackNumber"] = longOrNull(cursor, idxTrack)?.toInt()
                        row["year"] = longOrNull(cursor, idxYear)?.toInt()
                        row["sizeBytes"] = longOrNull(cursor, idxSize)
                        row["dateAddedSec"] = longOrNull(cursor, idxAdded)
                        row["dateModifiedSec"] = longOrNull(cursor, idxModified)
                        row["mimeType"] = stringOrNull(cursor, idxMime)
                        row["bitrate"] = longOrNull(cursor, idxBitrate)?.toInt()
                        row["folderPath"] = path?.let { dirOf(it) }
                        row["fileName"] = path?.let { nameOf(it) }
                        row["isHidden"] = isHiddenPath(path)
                        rows.add(row)
                    }
                }

                // ── Conservative folder filtering ─────────────────────────────
                // Group rows by folder so we can evaluate each folder once.
                val byFolder = rows.groupBy { it["folderPath"] as? String ?: "" }

                // Cache of folder -> immediate child file names (lowercased).
                // Only folders that actually hold audio rows are inspected.
                val folderChildrenCache = mutableMapOf<String, List<String>>()

                fun getFolderChildren(folder: String): List<String> {
                    return folderChildrenCache.getOrPut(folder) {
                        try {
                            File(folder).listFiles()?.map { it.name.lowercase() } ?: emptyList()
                        } catch (_: Exception) {
                            emptyList()
                        }
                    }
                }

                // Project/DAW marker extensions. Deliberately NOT generic
                // archives/databases: a backup phone may keep .zip/.db sidecars
                // in real music folders too.
                val markerExts = setOf(
                    "vlc", "aup", "aup3", "prproj", "veg", "flp", "als", "rpp",
                    "band", "ptx", "cpr", "logicx", "sesx", "omf", "aaf", "mxr",
                    "vip", "zvr", "acd", "hea", "mmp", "mus", "npr", "sfk", "sfl",
                    "drp"
                )

                // Individual rows that are almost certainly corrupt/project
                // data: no duration at all and an impossibly small file.
                val dropRowIds = mutableSetOf<Long>()
                for (row in rows) {
                    val dur = row["durationMs"] as? Long
                    val size = row["sizeBytes"] as? Long
                    if ((dur == null || dur == 0L) && size != null && size < 64 * 1024) {
                        (row["id"] as? Long)?.let { dropRowIds.add(it) }
                    }
                }

                val dropFolders = mutableSetOf<String>()

                for ((folder, folderRows) in byFolder) {
                    if (folder.isBlank()) continue

                    // If every row is already suspect, the folder is not music.
                    if (folderRows.all { row ->
                            val id = row["id"] as? Long
                            id != null && id in dropRowIds
                        }) {
                        dropFolders.add(folder)
                        continue
                    }

                    // DAW/project marker file sitting next to the audio rows.
                    val hasMarker = getFolderChildren(folder).any { name ->
                        name.substringAfterLast('.').lowercase() in markerExts
                    }
                    if (hasMarker) {
                        dropFolders.add(folder)
                        continue
                    }

                    // Numeric-named folder with exactly one untagged audio row.
                    // Backup/project folders often look like "12345" with one
                    // export inside; a real numeric album is multi-track or
                    // carries artist/album metadata.
                    val folderName = nameOf(folder)
                    if (Regex("^\\d{1,8}$").matches(folderName) && folderRows.size == 1) {
                        val onlyRow = folderRows[0]
                        val artist = onlyRow["artist"] as? String
                        val album = onlyRow["album"] as? String
                        val noUsefulMeta =
                            (artist.isNullOrBlank() || artist == "<unknown>") &&
                            (album.isNullOrBlank() || album == "<unknown>")
                        if (noUsefulMeta) {
                            dropFolders.add(folder)
                        }
                    }
                }

                // Filter out dropped folders/rows, keep the original sort order.
                val filteredRows = rows.filter { row ->
                    val fp = row["folderPath"] as? String ?: ""
                    val id = row["id"] as? Long
                    fp !in dropFolders && (id == null || id !in dropRowIds)
                }

                // Back to the platform main thread — MethodChannel results
                // must be delivered there.
                runOnUiThread { result.success(filteredRows) }

            } catch (e: Exception) {
                runOnUiThread {
                    result.error("SCAN", e.message ?: "MediaStore scan failed.", null)
                }
            }
        }.start()
    }

    /**
     * Updates the user-editable MediaStore row for one audio file. MediaStore
     * is the library index, not the file's ID3/Vorbis tag block: on Android 10+
     * apps may only modify rows they own, so a SecurityException is surfaced
     * to Dart instead of being silently swallowed. The next scan keeps these
     * values because the scanner reads the same columns.
     */
    private fun updateAudioTags(args: Map<*, *>, result: MethodChannel.Result) {
        val id = (args["id"] as? Number)?.toLong()
            ?: throw IllegalArgumentException("Missing track id")
        val values = ContentValues()
        (args["title"] as? String)?.let {
            values.put(MediaStore.Audio.Media.TITLE, it)
        }
        (args["artist"] as? String)?.let {
            values.put(MediaStore.Audio.Media.ARTIST, it)
        }
        (args["album"] as? String)?.let {
            values.put(MediaStore.Audio.Media.ALBUM, it)
        }
        if (args.containsKey("year")) {
            val year = (args["year"] as? Number)?.toInt()
            if (year == null) values.putNull(MediaStore.Audio.Media.YEAR)
            else values.put(MediaStore.Audio.Media.YEAR, year)
        }
        if (args.containsKey("trackNumber")) {
            val track = (args["trackNumber"] as? Number)?.toInt()
            if (track == null) values.putNull(MediaStore.Audio.Media.TRACK)
            else values.put(MediaStore.Audio.Media.TRACK, track)
        }
        if (values.size() == 0) {
            result.success(false)
            return
        }
        val uri = ContentUris.withAppendedId(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            id
        )
        try {
            result.success(contentResolver.update(uri, values, null, null) > 0)
        } catch (se: SecurityException) {
            result.error(
                "SECURITY",
                "Android does not allow Spotilark to edit this file's library tags.",
                null
            )
        }
    }

    /**
     * Sets the full audio file as the default ringtone. Android treats
     * WRITE_SETTINGS as a special permission: when it is missing we open the
     * per-app grant screen and let Dart tell the user to try again.
     *
     * Trimming is deliberately not faked here. Cutting MP3/AAC without a full
     * decode+re-encode stack is not something MediaMuxer can do, so v1 sets
     * the full track and leaves trimming for the later audio-editor work.
     */
    private fun setRingtone(id: Long, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !Settings.System.canWrite(this)
        ) {
            val intent = Intent(
                Settings.ACTION_MANAGE_WRITE_SETTINGS,
                Uri.parse("package:$packageName")
            )
            try {
                startActivity(intent)
                result.success("permission")
            } catch (t: Throwable) {
                result.error("ringtone_settings", t.message, null)
            }
            return
        }
        val uri = ContentUris.withAppendedId(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            id
        )
        try {
            RingtoneManager.setActualDefaultRingtoneUri(
                this,
                RingtoneManager.TYPE_RINGTONE,
                uri
            )
            result.success("ok")
        } catch (se: SecurityException) {
            result.success("permission")
        } catch (t: Throwable) {
            result.error("ringtone_error", t.message, null)
        }
    }

    // ── Video scan (M4) ────────────────────────────────────────────────────

    /**
     * Same shape as [scanAudio] but for MediaStore video. Called only when the
     * video permission is already granted (the Dart repository checks first).
     * Filters to real video MIME types so project files (e.g. next-env.d,
     * next.config) that MediaStore may have indexed as video are excluded.
     */
    private fun scanVideo(result: MethodChannel.Result) {
        if (!hasVideoPermission()) {
            result.error("PERMISSION", "Video permission not granted.", null)
            return
        }

        Thread {
            try {
                val rows = ArrayList<HashMap<String, Any?>>()

                val projection = arrayOf(
                    MediaStore.Video.Media._ID,
                    MediaStore.Video.Media.TITLE,
                    MediaStore.Video.Media.DURATION,
                    MediaStore.Video.Media.SIZE,
                    MediaStore.Video.Media.DATE_ADDED,
                    MediaStore.Video.Media.DATE_MODIFIED,
                    MediaStore.Video.Media.MIME_TYPE,
                    MediaStore.Video.Media.DATA
                )

                // Only accept known video MIME types. MediaStore's video table
                // can contain non-video files (e.g. project config files) that
                // were misclassified; the MIME filter keeps the list clean.
                val videoMimePrefixes = listOf(
                    "video/mp4",
                    "video/x-matroska",
                    "video/webm",
                    "video/quicktime",
                    "video/x-msvideo",       // .avi
                    "video/x-ms-wmv",        // .wmv
                    "video/x-flv",           // .flv
                    "video/mpeg",            // .mpg, .mpeg
                    "video/mp2t",            // .ts, .m2ts
                    "video/3gpp",            // .3gp
                    "video/3gpp2",           // .3g2
                )
                val selection = videoMimePrefixes
                    .map { "${MediaStore.Video.Media.MIME_TYPE} LIKE '$it%'" }
                    .joinToString(" OR ")
                // Second guard: the file extension must be a real video one.
                // MediaStore sometimes labels project files (next-env.d,
                // next.config) as video/*; the extension test drops them.
                val videoExtensions = setOf(
                    "mp4", "mkv", "webm", "mov", "avi", "wmv", "flv",
                    "mpg", "mpeg", "ts", "m2ts", "m4v", "3gp", "3g2",
                )

                contentResolver.query(
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    null,
                    "${MediaStore.Video.Media.DATE_ADDED} DESC"
                )?.use { cursor ->
                    val idxId = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
                    val idxTitle = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.TITLE)
                    val idxDuration = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DURATION)
                    val idxSize = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.SIZE)
                    val idxAdded = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATE_ADDED)
                    val idxModified = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATE_MODIFIED)
                    val idxMime = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.MIME_TYPE)
                    val idxPath = cursor.getColumnIndex(MediaStore.Video.Media.DATA)

                    while (cursor.moveToNext()) {
                        val path = if (idxPath >= 0 && !cursor.isNull(idxPath))
                            cursor.getString(idxPath) else null

                        if (path != null) {
                            val ext = path.substringAfterLast('.', "").lowercase()
                            if (ext !in videoExtensions) continue
                        }

                        val row = HashMap<String, Any?>()
                        row["id"] = cursor.getLong(idxId)
                        row["title"] = stringOrNull(cursor, idxTitle)
                        row["durationMs"] = longOrNull(cursor, idxDuration)
                        row["sizeBytes"] = longOrNull(cursor, idxSize)
                        row["dateAddedSec"] = longOrNull(cursor, idxAdded)
                        row["dateModifiedSec"] = longOrNull(cursor, idxModified)
                        row["mimeType"] = stringOrNull(cursor, idxMime)
                        row["folderPath"] = path?.let { dirOf(it) }
                        row["fileName"] = path?.let { nameOf(it) }
                        row["isHidden"] = isHiddenPath(path)
                        rows.add(row)
                    }
                }

                runOnUiThread { result.success(rows) }

            } catch (e: Exception) {
                runOnUiThread {
                    result.error("SCAN", e.message ?: "Video scan failed.", null)
                }
            }
        }.start()
    }

    // ── Art (M4) ───────────────────────────────────────────────────────────

    /**
     * Album cover bytes for `content://media/external/audio/albumart/{id}`.
     * A missing cover is NORMAL (no embedded art / no album row) — returns
     * null rather than an error, so the Dart side caches the miss.
     */
    private fun albumArt(result: MethodChannel.Result, albumId: Long) {
        // album_id 0 is MediaStore's "no album"; untagged/voice recordings
        // share it, and resolving it can surface an unrelated image as cover.
        if (albumId <= 0L) {
            result.success(null)
            return
        }
        Thread {
            try {
                val uri = ContentUris.withAppendedId(
                    Uri.parse("content://media/external/audio/albumart"),
                    albumId
                )
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                runOnUiThread { result.success(bytes) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }.start()
    }

    /**
     * Video thumbnail bytes. `getThumbnail` is the pre-Q API (still fine on Q+);
     * `loadThumbnail` is the Q+ replacement for when it returns null.
     */
    private fun videoThumb(result: MethodChannel.Result, videoId: Long) {
        Thread {
            try {
                var bitmap = MediaStore.Video.Thumbnails.getThumbnail(
                    contentResolver,
                    videoId,
                    MediaStore.Video.Thumbnails.MINI_KIND,
                    null
                )
                if (bitmap == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val uri = ContentUris.withAppendedId(
                        MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                        videoId
                    )
                    bitmap = contentResolver.loadThumbnail(uri, Size(320, 180), null)
                }
                val stream = ByteArrayOutputStream()
                bitmap?.compress(Bitmap.CompressFormat.JPEG, 75, stream)
                runOnUiThread { result.success(stream.toByteArray()) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }.start()
    }

    // ── Helpers ────────────────────────────────────────────────────────────

    // ── M6 equalizer (audiofx) ─────────────────────────────────────────────

    private var effectsAttached = false

    /**
     * (Re)creates the four effects against [sessionId]. Every constructor is
     * guarded: OEMs legitimately refuse BassBoost/Virtualizer/Loudness on
     * some outputs, and that must degrade the panel, not crash the app.
     */
    private fun attachEffects(sessionId: Int) {
        if (effectsAttached && sessionId == eqSessionId) return
        releaseEffects()
        eqSessionId = sessionId
        try {
            eq = Equalizer(0, sessionId)
        } catch (t: Throwable) {
            eq = null
        }
        try {
            bb = BassBoost(0, sessionId)
        } catch (t: Throwable) {
            bb = null
        }
        try {
            vz = Virtualizer(0, sessionId)
        } catch (t: Throwable) {
            vz = null
        }
        try {
            loudness = LoudnessEnhancer(sessionId)
        } catch (t: Throwable) {
            loudness = null
        }
        effectsAttached = true
        // Standard session broadcast so the system EQ panel (and other apps)
        // know a music session is effect-capable — usual player hygiene.
        try {
            sendBroadcast(
                Intent(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION)
                    .putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
                    .putExtra(AudioEffect.EXTRA_PACKAGE_NAME, packageName)
                    .putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
            )
        } catch (t: Throwable) {
            // Non-fatal: only advisory for third-party panels.
        }
    }

    /**
     * Authoritative snapshot of effect state — the reply shape of every
     * mutating call. Each field is individually guarded: a broken OEM
     * getter yields the default, never a channel error.
     */
    private fun effectInfo(): Map<String, Any?> {
        val bandCount = runCatching { eq?.numberOfBands?.toInt() ?: 0 }.getOrDefault(0)
        return mapOf(
            "supported" to runCatching { eq != null && eq!!.hasControl() }.getOrDefault(false),
            "enabled" to runCatching { eq?.enabled ?: false }.getOrDefault(false),
            "bandCount" to bandCount,
            "levelRange" to runCatching {
                eq!!.bandLevelRange.map { it.toInt() }
            }.getOrDefault(listOf(0, 0)),
            "centerFreqs" to runCatching {
                // getCenterFreq is millihertz (Android AudioEffect quirk) —
                // hand the Dart side plain Hz.
                (0 until bandCount).map { eq!!.getCenterFreq(it.toShort()) / 1000 }
            }.getOrDefault(emptyList()),
            "levels" to runCatching {
                (0 until bandCount).map { eq!!.getBandLevel(it.toShort()).toInt() }
            }.getOrDefault(emptyList()),
            "presetIndex" to runCatching { eq?.currentPreset?.toInt() ?: -1 }.getOrDefault(-1),
            "presets" to runCatching {
                (0 until (eq?.numberOfPresets ?: 0)).mapNotNull { eq!!.getPresetName(it.toShort()) }
            }.getOrDefault(emptyList<String>()),
            "bbSupported" to runCatching {
                bb != null && bb!!.hasControl() && bb!!.getStrengthSupported()
            }.getOrDefault(false),
            "bbStrength" to runCatching { bb?.getRoundedStrength()?.toInt() ?: 0 }.getOrDefault(0),
            "vzSupported" to runCatching {
                vz != null && vz!!.hasControl() && vz!!.getStrengthSupported()
            }.getOrDefault(false),
            "vzStrength" to runCatching { vz?.getRoundedStrength()?.toInt() ?: 0 }.getOrDefault(0),
            // LoudnessEnhancer exposes no range getter — the client owns the
            // preamp slider range (see design doc §3).
            "preampSupported" to runCatching {
                loudness != null && loudness!!.hasControl()
            }.getOrDefault(false),
            "preampGain" to runCatching { loudness?.getTargetGain()?.toInt() ?: 0 }.getOrDefault(0),
        )
    }

    private fun releaseEffects() {
        if (eqSessionId >= 0) {
            try {
                sendBroadcast(
                    Intent(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION)
                        .putExtra(AudioEffect.EXTRA_AUDIO_SESSION, eqSessionId)
                        .putExtra(AudioEffect.EXTRA_PACKAGE_NAME, packageName)
                )
            } catch (t: Throwable) {
                // Advisory only.
            }
        }
        try {
            eq?.release()
        } catch (t: Throwable) {
        }
        try {
            bb?.release()
        } catch (t: Throwable) {
        }
        try {
            vz?.release()
        } catch (t: Throwable) {
        }
        try {
            loudness?.release()
        } catch (t: Throwable) {
        }
        eq = null
        bb = null
        vz = null
        loudness = null
        effectsAttached = false
        eqSessionId = -1
    }

    override fun onDestroy() {
        releaseEffects()
        releaseIdentifyRecorder()
        super.onDestroy()
    }

    // M12 — Mobile YouTube download service bridge
    private fun startDownloadService(args: Map<*, *>, result: MethodChannel.Result) {
        val videoId = args["videoId"] as? String ?: return result.error("INVALID_ARGS", "Missing videoId", null)
        val url = args["url"] as? String ?: return result.error("INVALID_ARGS", "Missing url", null)
        val destPath = args["destPath"] as? String ?: return result.error("INVALID_ARGS", "Missing destPath", null)
        val title = args["title"] as? String ?: videoId
        val totalBytes = (args["totalBytes"] as? Number)?.toLong() ?: 0L

        val headers = mutableMapOf<String, String>()
        (args["headers"] as? Map<*, *>)?.forEach { (k, v) ->
            headers[k as String] = v as String
        }

        val intent = Intent(this, DownloadService::class.java).apply {
            action = DownloadService.ACTION_START
            putExtra(DownloadService.EXTRA_VIDEO_ID, videoId)
            putExtra(DownloadService.EXTRA_URL, url)
            putExtra(DownloadService.EXTRA_DEST_PATH, destPath)
            putExtra(DownloadService.EXTRA_TITLE, title)
            putExtra(DownloadService.EXTRA_TOTAL_BYTES, totalBytes)
            putExtra(DownloadService.EXTRA_HEADERS, android.os.Bundle().apply {
                headers.forEach { putString(it.key, it.value) }
            })
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        result.success(true)
    }

    private fun cancelDownloadService(result: MethodChannel.Result) {
        val intent = Intent(this, DownloadService::class.java).apply {
            action = DownloadService.ACTION_CANCEL
        }
        startService(intent)
        result.success(true)
    }

    // Connect host foreground service bridge
    private fun startConnectHostService(result: MethodChannel.Result) {
        val intent = Intent(this, ConnectHostService::class.java).apply {
            action = ConnectHostService.ACTION_START
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        result.success(true)
    }

    private fun stopConnectHostService(result: MethodChannel.Result) {
        val intent = Intent(this, ConnectHostService::class.java).apply {
            action = ConnectHostService.ACTION_STOP
        }
        startService(intent)
        result.success(true)
    }

    private fun stringOrNull(cursor: android.database.Cursor, index: Int): String? =
        if (index < 0 || cursor.isNull(index)) null else cursor.getString(index)

    private fun longOrNull(cursor: android.database.Cursor, index: Int): Long? =
        if (index < 0 || cursor.isNull(index)) null else cursor.getLong(index)

    /** "/storage/emulated/0/Music/Album/song.mp3" -> "/storage/emulated/0/Music/Album" */
    private fun dirOf(path: String): String {
        val i = path.lastIndexOf('/')
        return if (i > 0) path.substring(0, i) else "/"
    }

    private fun nameOf(path: String): String {
        val i = path.lastIndexOf('/')
        return if (i >= 0 && i < path.length - 1) path.substring(i + 1) else path
    }

    /** Any path segment starting with "." marks a hidden folder (Lark's vault). */
    private fun isHiddenPath(path: String?): Boolean {
        if (path == null) return false
        return path.split('/').any { it.startsWith(".") && it.length > 1 }
    }
}
