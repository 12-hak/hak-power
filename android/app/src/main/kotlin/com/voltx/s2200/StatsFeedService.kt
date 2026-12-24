package com.voltx.s2200

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Foreground service that keeps the Hak Power process (and its Dart isolate,
 * which hosts the LAN stats HTTP server) alive while the app is in the
 * background, e.g. when Maps is in front on a head unit.
 * It does not serve HTTP itself; the server lives in Dart.
 */
class StatsFeedService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
            return START_NOT_STICKY
        }
        ensureChannel()
        val notif = buildNotif()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notif)
        }
        // Not sticky: after a process kill there is no Dart isolate to serve from
        // until Hak Power is opened again.
        return START_NOT_STICKY
    }

    private fun buildNotif(): Notification {
        val open = PendingIntent.getActivity(
            this,
            2,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        b.setContentTitle("Sharing stats on local Wi-Fi")
            .setContentText("Hak Power LAN stats feed is on")
            .setSmallIcon(android.R.drawable.stat_notify_sync_noanim)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (Build.VERSION.SDK_INT >= 21) {
            b.setCategory(Notification.CATEGORY_SERVICE)
            b.setVisibility(Notification.VISIBILITY_PUBLIC)
        }
        return b.build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val ch = NotificationChannel(CHANNEL, "LAN stats sharing", NotificationManager.IMPORTANCE_LOW)
        ch.setDescription("Shown while Hak Power shares stats on local Wi-Fi")
        ch.enableVibration(false)
        ch.setSound(null, null)
        getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
    }

    companion object {
        const val CHANNEL = "hak-lan-stats"
        const val NOTIF_ID = 2202
        const val ACTION_STOP = "hak.lanstats.STOP"

        fun start(ctx: Context) {
            val i = Intent(ctx, StatsFeedService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, StatsFeedService::class.java))
        }
    }
}
