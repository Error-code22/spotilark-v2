package com.spotilark.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.annotation.Nullable
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Foreground service for background YouTube audio downloads.
 *
 * Keeps the download alive when the app is backgrounded. Communicates with
 * Dart via a MethodChannel on "spotilark/download". The Dart side starts
 * the service with an intent containing the videoId, URL, headers, and
 * destination path. Progress is sent back through the same channel.
 *
 * The service holds a partial wake lock so the CPU stays on during the
 * download. It releases the lock and stops itself when the download finishes,
 * fails, or is cancelled.
 */
class DownloadService : Service() {

    companion object {
        const val CHANNEL_ID = "spotilark_downloads"
        const val CHANNEL_NAME = "Spotilark Downloads"
        const val METHOD_CHANNEL = "spotilark/download"

        const val ACTION_START = "start"
        const val ACTION_CANCEL = "cancel"
        const val ACTION_PROGRESS = "progress"
        const val ACTION_COMPLETE = "complete"
        const val ACTION_ERROR = "error"

        const val EXTRA_VIDEO_ID = "videoId"
        const val EXTRA_URL = "url"
        const val EXTRA_HEADERS = "headers"
        const val EXTRA_DEST_PATH = "destPath"
        const val EXTRA_TOTAL_BYTES = "totalBytes"
        const val EXTRA_TITLE = "title"
        const val EXTRA_PROGRESS = "progress"
        const val EXTRA_BYTES_WRITTEN = "bytesWritten"
        const val EXTRA_MESSAGE = "message"

        const val NOTIFICATION_ID = 1001
        const val CHUNK_SIZE = 2 * 1024 * 1024 // 2 MiB

        private var methodChannel: MethodChannel? = null
        private var flutterEngine: io.flutter.embedding.engine.FlutterEngine? = null

        fun setMethodChannel(channel: MethodChannel) {
            methodChannel = channel
        }

        fun setFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
            flutterEngine = engine
        }
    }

    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var currentDownload: DownloadTask? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var notificationManager: NotificationManager? = null

    /// Flutter's MethodChannel must be called on the main thread. Download
    /// callbacks arrive on the executor thread; posting them here avoids the
    /// "Methods marked with @UiThread must be executed on the main thread"
    /// crash that closed the app when a download finished.
    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        acquireWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) return START_NOT_STICKY

        val action = intent.action
        when (action) {
            ACTION_START -> startDownload(intent)
            ACTION_CANCEL -> cancelDownload()
            else -> {}
        }
        return START_NOT_STICKY
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Background audio downloads from YouTube"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun acquireWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Spotilark:Download")
        wakeLock?.acquire()
    }

    private fun releaseWakeLock() {
        wakeLock?.release()
        wakeLock = null
    }

    private fun startDownload(intent: Intent) {
        val videoId = intent.getStringExtra(EXTRA_VIDEO_ID) ?: return
        val url = intent.getStringExtra(EXTRA_URL) ?: return
        val destPath = intent.getStringExtra(EXTRA_DEST_PATH) ?: return
        val title = intent.getStringExtra(EXTRA_TITLE) ?: videoId
        val totalBytes = intent.getLongExtra(EXTRA_TOTAL_BYTES, 0L)

        // Headers are passed as a Map<String, String> via putExtra(Bundle)
        val headersBundle = intent.getBundleExtra(EXTRA_HEADERS)
        val headers = mutableMapOf<String, String>()
        headersBundle?.keySet()?.forEach { key ->
            val value = headersBundle.getString(key)
            if (value != null) headers[key] = value
        }

        // Cancel any existing download
        currentDownload?.cancel()

        val task = DownloadTask(
            videoId = videoId,
            url = url,
            headers = headers,
            destPath = destPath,
            title = title,
            totalBytes = totalBytes,
            onProgress = { progress, bytesWritten ->
                sendProgress(videoId, title, progress, bytesWritten)
            },
            onComplete = { success, message ->
                downloadComplete(videoId, title, success, message)
            },
        )

        currentDownload = task
        executor.execute(task)

        // Show initial notification
        showNotification(title, "Downloading\u2026", 0.0)
    }

    private fun cancelDownload() {
        currentDownload?.cancel()
        currentDownload = null
        stopSelf()
    }

    private fun sendProgress(videoId: String, title: String, progress: Double, bytesWritten: Long) {
        runOnMain {
            methodChannel?.invokeMethod(ACTION_PROGRESS, mapOf(
                EXTRA_VIDEO_ID to videoId,
                EXTRA_PROGRESS to progress,
                EXTRA_BYTES_WRITTEN to bytesWritten,
            ))
            // Update notification with progress
            val percent = (progress * 100).toInt()
            showNotification(title, "Downloading\u2026 $percent%", progress)
        }
    }

    private fun downloadComplete(videoId: String, title: String, success: Boolean, message: String?) {
        runOnMain {
            methodChannel?.invokeMethod(
                if (success) ACTION_COMPLETE else ACTION_ERROR,
                mapOf(
                    EXTRA_VIDEO_ID to videoId,
                    EXTRA_MESSAGE to message,
                )
            )
            if (currentDownload?.videoId == videoId) currentDownload = null
            // Keep notification briefly to show completion, then dismiss
            showNotification(
                title,
                if (success) "Download complete" else "Download failed: $message",
                1.0,
                ongoing = false,
            )
        }
        // Stop service after a short delay so the user sees the final notification
        mainHandler.postDelayed({ stopSelf() }, 2000)
    }

    private fun showNotification(
        title: String,
        text: String,
        progress: Double,
        ongoing: Boolean = true,
    ) {
        val isIndeterminate = progress <= 0
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title.ifBlank { "Spotilark" })
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(ongoing)
            .setOnlyAlertOnce(true)
            .apply {
                if (!isIndeterminate) {
                    setProgress(100, (progress * 100).toInt(), false)
                }
            }
            .addAction(
                NotificationCompat.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Cancel",
                    android.app.PendingIntent.getService(
                        this,
                        0,
                        Intent(this, DownloadService::class.java).setAction(ACTION_CANCEL),
                        android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT
                    )
                ).build()
            )
            .build()

        startForeground(NOTIFICATION_ID, notification)
    }

    override fun onDestroy() {
        currentDownload?.cancel()
        executor.shutdownNow()
        releaseWakeLock()
        stopForeground(true)
        super.onDestroy()
    }

    @Nullable
    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Download task that runs on a background thread.
     * Uses HTTP Range requests for resumable downloads.
     */
    private inner class DownloadTask(
        val videoId: String,
        val url: String,
        val headers: Map<String, String>,
        val destPath: String,
        val title: String,
        val totalBytes: Long,
        private val onProgress: (Double, Long) -> Unit,
        private val onComplete: (Boolean, String?) -> Unit,
    ) : Runnable {

        @Volatile private var cancelled = false
        private var connection: HttpURLConnection? = null
        private var outputStream: FileOutputStream? = null

        override fun run() {
            val partFile = File("$destPath.part")
            val destFile = File(destPath)
            val parentDir = partFile.parentFile
            if (parentDir != null && !parentDir.exists()) {
                parentDir.mkdirs()
            }

            var bytesWritten = 0L
            try {
                // Resume from existing .part file
                if (partFile.exists()) {
                    bytesWritten = partFile.length()
                }

                while (!cancelled) {
                    val start = bytesWritten
                    val end = start + CHUNK_SIZE - 1

                    connection = openConnection(start, end)
                    val conn = connection ?: break
                    val responseCode = conn.responseCode

                    if (responseCode == HttpURLConnection.HTTP_FORBIDDEN) {
                        // 403 — Dart side handles re-resolve; we just report error
                        onComplete(false, "HTTP 403 - URL expired")
                        return
                    }

                    // Server ignored the Range header and sent the whole file:
                    // restart cleanly instead of appending a duplicate copy.
                    if (responseCode == HttpURLConnection.HTTP_OK && bytesWritten > 0) {
                        conn.disconnect()
                        connection = null
                        FileOutputStream(partFile, false).close()
                        bytesWritten = 0
                        continue
                    }

                    if (responseCode != HttpURLConnection.HTTP_OK &&
                        responseCode != HttpURLConnection.HTTP_PARTIAL) {
                        onComplete(false, "HTTP $responseCode")
                        return
                    }

                    val contentLength = conn.getHeaderField("Content-Length")?.toLongOrNull() ?: 0L
                    val inputStream = conn.inputStream
                    outputStream = FileOutputStream(partFile, true) // append

                    val buffer = ByteArray(8192)
                    var read = 0
                    var chunkBytes = 0L
                    while (!cancelled && inputStream.read(buffer).also { read = it } != -1) {
                        outputStream!!.write(buffer, 0, read)
                        bytesWritten += read
                        chunkBytes += read
                    }

                    inputStream.close()
                    outputStream?.close()
                    outputStream = null
                    conn.disconnect()
                    connection = null

                    // Progress update
                    val progress = if (totalBytes > 0) bytesWritten.toDouble() / totalBytes else 0.0
                    onProgress(progress, bytesWritten)

                    // Last chunk: the body was shorter than requested, or the
                    // advertised total size has been reached.
                    if (chunkBytes < CHUNK_SIZE) break
                    if (contentLength > 0 && contentLength < CHUNK_SIZE) break
                    if (totalBytes > 0 && bytesWritten >= totalBytes) break
                }

                // Rename .part to final file
                if (!cancelled) {
                    if (destFile.exists()) destFile.delete()
                    if (!partFile.renameTo(destFile)) {
                        onComplete(false, "Could not finalize file")
                        return
                    }
                    onComplete(true, null)
                }
            } catch (e: IOException) {
                if (!cancelled) {
                    onComplete(false, "IO error: ${e.message}")
                }
            } catch (e: Exception) {
                if (!cancelled) {
                    onComplete(false, "Error: ${e.message}")
                }
            } finally {
                cleanup()
            }
        }

        private fun openConnection(start: Long, end: Long): HttpURLConnection {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.requestMethod = "GET"
            conn.connectTimeout = 30000
            conn.readTimeout = 30000
            headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }
            conn.setRequestProperty("Range", "bytes=$start-$end")
            conn.connect()
            return conn
        }

        fun cancel() {
            cancelled = true
            cleanup()
        }

        private fun cleanup() {
            try { outputStream?.close() } catch (_: Exception) {}
            try { connection?.disconnect() } catch (_: Exception) {}
        }
    }
}
