package org.busapp.bus_app_commuter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class TripNotificationActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != TripTrackingForegroundService.ACTION_STOP_TRIP) {
            return
        }

        val (sessionId, apiBaseUrl) =
            TripTrackingForegroundService.stopFromNotificationAction(context.applicationContext)

        val deliveredToFlutter = TripTrackingPlatformBridge.dispatchStopRequested()

        if (!deliveredToFlutter && !sessionId.isNullOrBlank() && !apiBaseUrl.isNullOrBlank()) {
            val pendingResult = goAsync()
            TripTrackingForegroundService.deleteSessionBestEffort(
                apiBaseUrl = apiBaseUrl,
                sessionId = sessionId,
                onFinished = { pendingResult.finish() },
            )
        }
    }
}
