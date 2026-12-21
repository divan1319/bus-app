package org.busapp.bus_app_commuter

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.net.HttpURLConnection
import java.net.URL

data class TripNotificationData(
    val title: String,
    val statusText: String,
    val lockScreenActive: Boolean = true,
    val isReconnecting: Boolean = false,
    val reconnectBadgeText: String? = null,
    val privacyNotice: String = DEFAULT_PRIVACY_NOTICE,
) {
    companion object {
        const val DEFAULT_TITLE = "Viaje anónimo activo"
        const val DEFAULT_STATUS = "Enviando ubicación…"
        const val DEFAULT_PRIVACY_NOTICE =
            "Sin cuenta ni historial: tu ubicación solo se comparte mientras viajas y se elimina al detener."

        fun fromMap(map: Map<*, *>?): TripNotificationData {
            if (map == null) {
                return TripNotificationData(
                    title = DEFAULT_TITLE,
                    statusText = DEFAULT_STATUS,
                )
            }
            return TripNotificationData(
                title = (map["title"] as? String)?.takeIf { it.isNotBlank() } ?: DEFAULT_TITLE,
                statusText = (map["statusText"] as? String)?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_STATUS,
                lockScreenActive = (map["lockScreenActive"] as? Boolean) ?: true,
                isReconnecting = (map["isReconnecting"] as? Boolean) ?: false,
                reconnectBadgeText = (map["reconnectBadgeText"] as? String)
                    ?.takeIf { it.isNotBlank() },
                privacyNotice = (map["privacyNotice"] as? String)?.takeIf { it.isNotBlank() }
                    ?: DEFAULT_PRIVACY_NOTICE,
            )
        }
    }
}

class TripTrackingForegroundService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureNotificationChannels(applicationContext)

        val payload = currentNotification ?: TripNotificationData(
            title = intent?.getStringExtra(EXTRA_TITLE) ?: TripNotificationData.DEFAULT_TITLE,
            statusText = intent?.getStringExtra(EXTRA_STATUS)
                ?: TripNotificationData.DEFAULT_STATUS,
            lockScreenActive = intent?.getBooleanExtra(EXTRA_LOCK_ACTIVE, true) ?: true,
            isReconnecting = intent?.getBooleanExtra(EXTRA_RECONNECTING, false) ?: false,
            reconnectBadgeText = intent?.getStringExtra(EXTRA_RECONNECT_BADGE),
            privacyNotice = intent?.getStringExtra(EXTRA_PRIVACY_NOTICE)
                ?: TripNotificationData.DEFAULT_PRIVACY_NOTICE,
        )

        val notification = buildLiveNotification(applicationContext, payload)
        val foregroundType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        } else {
            0
        }

        val startedForeground = try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                foregroundType,
            )
            true
        } catch (e: SecurityException) {
            Log.w(TAG, "Unable to enter foreground location service: ${e.message}")
            false
        } catch (e: IllegalStateException) {
            Log.w(TAG, "Foreground service start rejected by OS: ${e.message}")
            false
        }

        if (!startedForeground || !isTrackingDesired) {
            isServiceRunning = false
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        isServiceRunning = true
        acquireWakeLock()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        val (sessionId, apiBaseUrl) = clearSessionState()
        isTrackingDesired = false
        isServiceRunning = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        NotificationManagerCompat.from(applicationContext).cancel(NOTIFICATION_ID)
        stopSelf()
        if (!sessionId.isNullOrBlank() && !apiBaseUrl.isNullOrBlank()) {
            deleteSessionBestEffort(apiBaseUrl, sessionId)
        }
    }

    override fun onDestroy() {
        releaseWakeLock()
        isServiceRunning = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    @SuppressLint("WakelockTimeout")
    private fun acquireWakeLock() {
        val currentLock = wakeLock
        if (currentLock != null && currentLock.isHeld) return
        val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "$packageName:TripTrackingWakeLock",
        ).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
    }

    private fun releaseWakeLock() {
        try {
            val currentLock = wakeLock
            if (currentLock != null && currentLock.isHeld) {
                currentLock.release()
            }
        } catch (_: Throwable) {
            // Ignore wake lock release errors during shutdown.
        } finally {
            wakeLock = null
        }
    }

    companion object {
        private const val TAG = "TripTrackingFGS"

        const val CHANNEL_ID_LIVE = "bus_app_trip_tracking_live"
        const val CHANNEL_ID_ALERTS = "bus_app_trip_tracking_alerts"
        private const val LEGACY_CHANNEL_ID = "bus_app_trip_tracking"

        const val NOTIFICATION_ID = 9042
        const val PAUSED_ALERT_NOTIFICATION_ID = 9043

        const val ACTION_STOP_TRIP = "org.busapp.commuter.action.STOP_TRIP"

        private const val REQUEST_CODE_OPEN_APP = 90420
        private const val REQUEST_CODE_STOP_TRIP = 90421
        private const val REQUEST_CODE_OPEN_PAUSED_ALERT = 90430

        private const val EXTRA_TITLE = "title"
        private const val EXTRA_STATUS = "statusText"
        private const val EXTRA_LOCK_ACTIVE = "lockScreenActive"
        private const val EXTRA_RECONNECTING = "isReconnecting"
        private const val EXTRA_RECONNECT_BADGE = "reconnectBadgeText"
        private const val EXTRA_PRIVACY_NOTICE = "privacyNotice"

        private const val WAKE_LOCK_TIMEOUT_MS = 4 * 60 * 60 * 1000L

        @Volatile
        var isServiceRunning: Boolean = false
            private set

        @Volatile
        private var isTrackingDesired: Boolean = false

        @Volatile
        private var activeSessionId: String? = null

        @Volatile
        private var activeApiBaseUrl: String? = null

        @Volatile
        private var currentNotification: TripNotificationData? = null

        fun ensureNotificationChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return

            // Remove the legacy low-importance channel so notification settings stay tidy.
            manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)

            val liveChannel = NotificationChannel(
                CHANNEL_ID_LIVE,
                "Viaje anónimo en vivo",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description =
                    "Muestra el estado de tu viaje activo y te permite detenerlo desde la barra de notificaciones."
                setSound(null, null)
                enableVibration(false)
                enableLights(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(liveChannel)

            val alertChannel = NotificationChannel(
                CHANNEL_ID_ALERTS,
                "Avisos del viaje",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description =
                    "Te avisa si tu viaje anónimo se pausa automáticamente fuera de ruta o por inmovilidad."
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(alertChannel)
        }

        fun start(
            context: Context,
            sessionId: String,
            apiBaseUrl: String,
            payload: TripNotificationData,
        ): Boolean {
            ensureNotificationChannels(context)
            activeSessionId = sessionId
            activeApiBaseUrl = apiBaseUrl
            currentNotification = payload
            isTrackingDesired = true

            val intent = Intent(context, TripTrackingForegroundService::class.java).apply {
                putExtra(EXTRA_TITLE, payload.title)
                putExtra(EXTRA_STATUS, payload.statusText)
                putExtra(EXTRA_LOCK_ACTIVE, payload.lockScreenActive)
                putExtra(EXTRA_RECONNECTING, payload.isReconnecting)
                putExtra(EXTRA_RECONNECT_BADGE, payload.reconnectBadgeText)
                putExtra(EXTRA_PRIVACY_NOTICE, payload.privacyNotice)
            }

            return try {
                ContextCompat.startForegroundService(context, intent)
                true
            } catch (e: IllegalStateException) {
                Log.w(TAG, "Could not start foreground service: ${e.message}")
                isTrackingDesired = false
                clearSessionState()
                false
            } catch (e: SecurityException) {
                Log.w(TAG, "Missing permission for foreground service: ${e.message}")
                isTrackingDesired = false
                clearSessionState()
                false
            }
        }

        fun updateNotification(context: Context, payload: TripNotificationData) {
            currentNotification = payload
            if (!isTrackingDesired) return
            ensureNotificationChannels(context)
            notifyLiveIfPermitted(context, payload)
        }

        fun stop(context: Context) {
            isTrackingDesired = false
            isServiceRunning = false
            clearSessionState()
            context.stopService(Intent(context, TripTrackingForegroundService::class.java))
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        }

        fun stopFromNotificationAction(context: Context): Pair<String?, String?> {
            val previousSession = clearSessionState()
            isTrackingDesired = false
            isServiceRunning = false
            context.stopService(Intent(context, TripTrackingForegroundService::class.java))
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
            return previousSession
        }

        fun showPausedAlert(context: Context, title: String, body: String) {
            ensureNotificationChannels(context)
            if (!hasNotificationPermission(context)) return

            val openIntent = buildOpenAppPendingIntent(
                context,
                REQUEST_CODE_OPEN_PAUSED_ALERT,
            )
            val notification = NotificationCompat.Builder(context, CHANNEL_ID_ALERTS)
                .setSmallIcon(R.drawable.ic_stat_trip_live)
                .setColor(ContextCompat.getColor(context, R.color.trip_notif_warning))
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(openIntent)
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .build()

            notifySafely(context, PAUSED_ALERT_NOTIFICATION_ID, notification)
        }

        fun clearPausedAlert(context: Context) {
            NotificationManagerCompat.from(context).cancel(PAUSED_ALERT_NOTIFICATION_ID)
        }

        fun deleteSessionBestEffort(
            apiBaseUrl: String,
            sessionId: String,
            onFinished: (() -> Unit)? = null,
        ) {
            val normalizedBase = apiBaseUrl.trimEnd('/')
            if (normalizedBase.isEmpty() || sessionId.isBlank()) {
                onFinished?.invoke()
                return
            }
            Thread {
                var connection: HttpURLConnection? = null
                try {
                    val url = URL("$normalizedBase/api/v1/telemetry/session/$sessionId")
                    connection = (url.openConnection() as? HttpURLConnection)?.apply {
                        requestMethod = "DELETE"
                        connectTimeout = 4000
                        readTimeout = 4000
                    }
                    connection?.responseCode
                } catch (e: Throwable) {
                    Log.d(TAG, "Best-effort session cleanup failed: ${e.message}")
                } finally {
                    connection?.disconnect()
                    onFinished?.invoke()
                }
            }.apply {
                isDaemon = true
                start()
            }
        }

        private fun clearSessionState(): Pair<String?, String?> {
            val pair = Pair(activeSessionId, activeApiBaseUrl)
            activeSessionId = null
            activeApiBaseUrl = null
            currentNotification = null
            return pair
        }

        private fun notifyLiveIfPermitted(context: Context, payload: TripNotificationData) {
            if (!hasNotificationPermission(context)) return
            val notification = buildLiveNotification(context, payload)
            notifySafely(context, NOTIFICATION_ID, notification)
        }

        private fun hasNotificationPermission(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                return NotificationManagerCompat.from(context).areNotificationsEnabled()
            }
            return ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        }

        @SuppressLint("MissingPermission")
        private fun notifySafely(context: Context, id: Int, notification: Notification) {
            try {
                NotificationManagerCompat.from(context).notify(id, notification)
            } catch (e: SecurityException) {
                Log.w(TAG, "Notification post skipped due to missing permission: ${e.message}")
            }
        }

        private fun buildOpenAppPendingIntent(
            context: Context,
            requestCode: Int,
        ): PendingIntent {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NEW_TASK
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getActivity(context, requestCode, launchIntent, flags)
        }

        private fun buildStopTripPendingIntent(context: Context): PendingIntent {
            val stopIntent = Intent(context, TripNotificationActionReceiver::class.java).apply {
                action = ACTION_STOP_TRIP
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getBroadcast(context, REQUEST_CODE_STOP_TRIP, stopIntent, flags)
        }

        private fun buildLiveNotification(
            context: Context,
            data: TripNotificationData,
        ): Notification {
            val openAppIntent = buildOpenAppPendingIntent(context, REQUEST_CODE_OPEN_APP)
            val stopTripIntent = buildStopTripPendingIntent(context)

            val dotRes = if (data.isReconnecting) {
                R.drawable.ic_trip_dot_warning
            } else {
                R.drawable.ic_trip_dot_live
            }

            val collapsedStatus = if (data.isReconnecting && !data.reconnectBadgeText.isNullOrBlank()) {
                data.reconnectBadgeText
            } else {
                data.statusText
            }

            val collapsedViews = RemoteViews(
                context.packageName,
                R.layout.notification_trip_collapsed,
            ).apply {
                setImageViewResource(R.id.trip_status_dot, dotRes)
                setTextViewText(R.id.trip_title, data.title)
                setTextViewText(R.id.trip_status, collapsedStatus)
                setOnClickPendingIntent(R.id.trip_stop_button, stopTripIntent)
            }

            val expandedViews = RemoteViews(
                context.packageName,
                R.layout.notification_trip_expanded,
            ).apply {
                setInt(
                    R.id.trip_card_container,
                    "setBackgroundResource",
                    if (data.isReconnecting) {
                        R.drawable.bg_trip_notification_card_warning
                    } else {
                        R.drawable.bg_trip_notification_card_live
                    },
                )
                setImageViewResource(R.id.trip_status_dot, dotRes)
                setTextViewText(R.id.trip_title, data.title)
                setTextViewText(R.id.trip_status, data.statusText)
                setViewVisibility(
                    R.id.trip_lock_row,
                    if (data.lockScreenActive) View.VISIBLE else View.GONE,
                )
                if (data.isReconnecting && !data.reconnectBadgeText.isNullOrBlank()) {
                    setTextViewText(R.id.trip_reconnect_badge, data.reconnectBadgeText)
                    setViewVisibility(R.id.trip_reconnect_badge, View.VISIBLE)
                } else {
                    setViewVisibility(R.id.trip_reconnect_badge, View.GONE)
                }
                setTextViewText(R.id.trip_privacy_notice, data.privacyNotice)
                setOnClickPendingIntent(R.id.trip_stop_button, stopTripIntent)
            }

            val accentColor = ContextCompat.getColor(
                context,
                if (data.isReconnecting) R.color.trip_notif_warning else R.color.trip_notif_live,
            )

            return NotificationCompat.Builder(context, CHANNEL_ID_LIVE)
                .setSmallIcon(R.drawable.ic_stat_trip_live)
                .setColor(accentColor)
                .setSubText(if (data.isReconnecting) "Sin red" else "En vivo")
                .setContentTitle(data.title)
                .setContentText(collapsedStatus)
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(collapsedViews)
                .setCustomBigContentView(expandedViews)
                .setContentIntent(openAppIntent)
                .setOngoing(true)
                .setAutoCancel(false)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setShowWhen(false)
                .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .build()
        }
    }
}
