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

/**
 * Foreground service penopang tunnel Forward: selama ada rule
 * enabled, notifikasi "MJR Files Forward — N tunnel aktif" tampil
 * dengan aksi Stop All, supaya Android tidak membunuh proses (dan
 * listener/sesi SSH engine) saat app di background.
 *
 * targetSdk 35: wajib foregroundServiceType di manifest +
 * permission FOREGROUND_SERVICE_DATA_SYNC untuk type dataSync, dan
 * startForeground membawa type yang sama. Catatan Android 15: FGS
 * dataSync dibatasi ±6 jam per 24 jam; onTimeout menghentikan
 * semua tunnel dengan bersih saat batas itu tercapai.
 */
class ForwardService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID, "Forward Tunnel",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Tunnel SSH Forward yang sedang jalan"
            }
        )
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {
        ForwardEngine.init(this, null)
        // Kontrak startForegroundService: startForeground wajib
        // dipanggil walau service akhirnya langsung berhenti
        // (race runner terminal sesudah start, atau restart sticky
        // tanpa rule autoStart). stopSelf tanpa itu crash
        // ForegroundServiceDidNotStartInTimeException di
        // Android 12+. Jumlah di notifikasi di-refresh di bawah
        // sesudah autoStart.
        if (!startForegroundCompat(
                buildNotification(ForwardEngine.activeCount())
            )
        ) {
            // Restart dari background ditolak sistem
            // (ForegroundServiceStartNotAllowedException):
            // berhenti bersih, bukan crash.
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_STOP_ALL) {
            ForwardEngine.stopAll()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        if (ForwardEngine.activeCount() == 0) {
            // Service dihidupkan ulang sistem sesudah proses mati:
            // naikkan lagi rule autoStart.
            ForwardEngine.autoStartAll()
        }
        if (ForwardEngine.activeCount() == 0) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        startForegroundCompat(
            buildNotification(ForwardEngine.activeCount())
        )
        return START_STICKY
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

    /** Android 15: batas waktu FGS dataSync habis. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        ForwardEngine.stopAll()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun buildNotification(activeCount: Int): Notification {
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
            Intent(this, ForwardService::class.java).apply {
                action = ACTION_STOP_ALL
            },
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_forward)
            .setContentTitle("MJR Files Forward")
            .setContentText("$activeCount tunnel aktif")
            .setContentIntent(openIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Stop All", stopIntent
                ).build()
            )
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "mjr_forward"
        private const val NOTIFICATION_ID = 4201
        const val ACTION_STOP_ALL = "com.bangmujer.mjrfiles.FORWARD_STOP_ALL"

        /** Naikkan/refresh FGS; dipanggil engine tiap jumlah berubah. */
        fun start(context: Context) {
            val intent = Intent(context, ForwardService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= 26) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                // Android 12+ menolak FGS dari background
                // (ForegroundServiceStartNotAllowedException):
                // tunnel tetap jalan selama proses hidup, FGS naik
                // lagi saat start berikutnya dari foreground.
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(
                    Intent(context, ForwardService::class.java)
                )
            } catch (e: Exception) {}
        }
    }
}
