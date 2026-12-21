package org.busapp.bus_app_commuter

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object TripTrackingPlatformBridge : MethodChannel.MethodCallHandler {

    private const val CHANNEL_NAME = "org.busapp.commuter/trip_tracking_service"

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var methodChannel: MethodChannel? = null

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        appContext = context.applicationContext
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
        methodChannel = channel
    }

    fun detach() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
    }

    fun dispatchStopRequested(): Boolean {
        val channel = methodChannel ?: return false
        mainHandler.post {
            try {
                channel.invokeMethod("stopRequested", null)
            } catch (_: Throwable) {
                // Ignore if engine detached between check and post.
            }
        }
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("NO_CONTEXT", "Application context is not attached.", null)
            return
        }

        when (call.method) {
            "initialize" -> {
                TripTrackingForegroundService.ensureNotificationChannels(context)
                result.success(null)
            }

            "startTracking" -> {
                val args = call.arguments as? Map<*, *>
                val sessionId = args?.get("sessionId") as? String ?: ""
                val apiBaseUrl = args?.get("apiBaseUrl") as? String ?: ""
                val payload = TripNotificationData.fromMap(args?.get("notification") as? Map<*, *>)
                val started = TripTrackingForegroundService.start(
                    context = context,
                    sessionId = sessionId,
                    apiBaseUrl = apiBaseUrl,
                    payload = payload,
                )
                result.success(started)
            }

            "updateNotification" -> {
                val payload = TripNotificationData.fromMap(call.arguments as? Map<*, *>)
                TripTrackingForegroundService.updateNotification(context, payload)
                result.success(null)
            }

            "showPausedAlert" -> {
                val args = call.arguments as? Map<*, *>
                val title = args?.get("title") as? String ?: "Viaje pausado"
                val body = args?.get("body") as? String ?: "Tu sesión anónima se detuvo."
                TripTrackingForegroundService.showPausedAlert(context, title, body)
                result.success(null)
            }

            "clearPausedAlert" -> {
                TripTrackingForegroundService.clearPausedAlert(context)
                result.success(null)
            }

            "setAppInForeground" -> {
                val args = call.arguments as? Map<*, *>
                val inForeground = (args?.get("inForeground") as? Boolean) ?: true
                if (inForeground) {
                    TripTrackingForegroundService.clearPausedAlert(context)
                }
                result.success(null)
            }

            "stopTracking" -> {
                TripTrackingForegroundService.stop(context)
                result.success(null)
            }

            "isRunning" -> {
                result.success(TripTrackingForegroundService.isServiceRunning)
            }

            else -> result.notImplemented()
        }
    }
}
