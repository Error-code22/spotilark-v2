package com.spotilark.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.annotation.Nullable
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.MethodChannel

/**
 * Foreground service that keeps the Connect host alive when the app is backgrounded.
 *
 * The Connect host runs an HttpServer on port 8787 with a WebSocket upgrade on /connect.
 * Android kills plain Dart isolates when backgrounded; this foreground service holds a
 * partial wake lock and shows an ongoing notification so the host survives Doze.
 *
 * Communicates with Dart via MethodChannel "spotilark/connectHost". Dart calls
 * startConnectHost when the host starts listening, and stopConnectHost when it stops.
 */
class ConnectHostService : Service() {

    companion object {
        const val CHANNEL_ID = "spotilark_connect_host"
        const val CHANNEL_NAME = "Connect Host"
        const val METHOD_CHANNEL = "spotilark/connectHost"

        const val ACTION_START = "startConnectHost"
        const val ACTION_STOP = "stopConnectHost"

        const val NOTIFICATION_ID = 1002

        private var methodChannel: MethodChannel? = null
        private var flutterEngine: io.flutter.embedding.engine.FlutterEngine? = null
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var notificationManager: NotificationManager? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        acquireWakeLock()
        showNotification()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        when (action) {
            ACTION_START -> {
                // Already started by the intent that launched us; just ensure notification is up.
                showNotification()
            }
            ACTION_STOP -> {
                stopSelf()
            }
            else -> {}
        }
        // START_STICKY: if the system kills us, restart and redeliver the last intent.
        return START_STICKY
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps your Spotilark library available to other devices"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun acquireWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Spotilark:ConnectHost")
        wakeLock?.acquire()
    }

    private fun releaseWakeLock() {
        wakeLock?.release()
        wakeLock = null
    }

    private fun showNotification() {
        val intent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Spotilark is hosting your library")
            .setContentText("Tap to open")
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(pendingIntent)
            .build()

        startForeground(NOTIFICATION_ID, notification)
    }

    override fun onDestroy() {
        releaseWakeLock()
        stopForeground(true)
        super.onDestroy()
    }

    @Nullable
    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Sets the MethodChannel for communicating with Dart.
     * Called from MainActivity when the Flutter engine is ready.
     */
    companion object {
        fun setMethodChannel(channel: MethodChannel) {
            methodChannel = channel
        }

        fun setFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
            flutterEngine = engine
        }
    }
}