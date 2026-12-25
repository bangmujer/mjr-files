package com.bangmujer.mjrfiles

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
import androidx.core.content.ContextCompat

/**
 * Foreground service penopang generasi AI Chat: selama loop
 * model/tool berjalan, notifikasi "AI Chat berjalan di
 * background" tampil dengan aksi Stop, supaya Android tidak
 * membunuh proses saat app di background / pindah layar.
 * Checkpoint persisten tetap ditulis tiap langkah; bila proses
 * tetap mati, chat dibuka lagi menunjukkan Lanjutkan.
 *
 * Type dataSync sama dengan ForwardService (permission sudah
 * ada); batas Android 15 ±6 jam/24 jam menghentikan bersih.
 */
class AIChatService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, "AI Chat",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Generasi AI Chat yang sedang jalan"
            }
        )
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {
        if (!startForegroundCompat(buildNotification())) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_STOP) {
            AIChatRuntime.requestStop()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    private fun startForegroundCompat(
        notification: Notification
    ): Boolean = try {
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(
                NOTIFICATION_ID, notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        true
    } catch (e: Exception) {
        false
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        AIChatRuntime.requestStop()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun buildNotification(): Notification {
        val openIntent = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )
        val stopIntent = PendingIntent.getService(
            this, 1,
            Intent(this, AIChatService::class.java).apply {
                action = ACTION_STOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_forward)
            .setContentTitle("MJR Files AI Chat")
            .setContentText(
                "Berjalan di background — checkpoint tersimpan " +
                    "tiap langkah")
            .setContentIntent(openIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Stop", stopIntent
                ).build()
            )
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "mjr_ai_chat"
        private const val NOTIFICATION_ID = 4712
        const val ACTION_STOP = "com.bangmujer.mjrfiles.AI_STOP"

        fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, AIChatService::class.java)
                )
            } catch (e: Exception) {
                // Start dari background ditolak sistem: loop tetap
                // jalan selama proses hidup, checkpoint jadi
                // jaring pengaman. Bukan crash.
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(
                    Intent(context, AIChatService::class.java)
                )
            } catch (e: Exception) { }
        }
    }
}
