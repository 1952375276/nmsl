package com.yourcompany.audioclipper

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * 导出前台服务：长时间 FFmpeg 合成期间保持进程优先级并显示进度通知，
 * 降低切后台 / 锁屏后被系统回收的概率；完成后改为一条「导出完成/失败」普通通知并自行停止。
 * 无需申请额外存储权限，仅使用 Android 13+ 的通知权限。
 */
class ExportForegroundService : Service() {
  companion object {
    private const val CHANNEL_ID = "audioclipper_export"
    private const val ONGOING_NOTIFICATION_ID = 4201
    private const val RESULT_NOTIFICATION_ID = 4202
    private const val EXTRA_NAME = "name"
    private const val EXTRA_PROGRESS = "progress"
    private const val EXTRA_DONE = "done"
    private const val EXTRA_FAILED = "failed"
    private const val EXTRA_BODY = "body"

    fun start(context: Context, name: String) {
      val intent = Intent(context, ExportForegroundService::class.java).apply {
        putExtra(EXTRA_NAME, name)
        putExtra(EXTRA_PROGRESS, 0)
        putExtra(EXTRA_DONE, false)
      }
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        context.startForegroundService(intent)
      } else {
        context.startService(intent)
      }
    }

    fun update(context: Context, name: String, progress: Int) {
      val intent = Intent(context, ExportForegroundService::class.java).apply {
        putExtra(EXTRA_NAME, name)
        putExtra(EXTRA_PROGRESS, progress.coerceIn(0, 100))
        putExtra(EXTRA_DONE, false)
      }
      context.startService(intent)
    }

    fun complete(context: Context, title: String, body: String, failed: Boolean) {
      val intent = Intent(context, ExportForegroundService::class.java).apply {
        putExtra(EXTRA_NAME, title)
        putExtra(EXTRA_BODY, body)
        putExtra(EXTRA_DONE, true)
        putExtra(EXTRA_FAILED, failed)
      }
      context.startService(intent)
    }

    private fun ensureChannel(context: Context) {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
      val manager = context.getSystemService(NotificationManager::class.java) ?: return
      if (manager.getNotificationChannel(CHANNEL_ID) != null) return
      val channel = NotificationChannel(
        CHANNEL_ID,
        "音频导出通知",
        NotificationManager.IMPORTANCE_LOW,
      ).apply {
        description = "显示导出进度与完成提醒"
        setShowBadge(false)
      }
      manager.createNotificationChannel(channel)
    }
  }

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    ensureChannel(this)
    val name = intent?.getStringExtra(EXTRA_NAME) ?: "音频导出"
    val done = intent?.getBooleanExtra(EXTRA_DONE, false) == true
    if (done) {
      val failed = intent?.getBooleanExtra(EXTRA_FAILED, false) == true
      val body = intent?.getStringExtra(EXTRA_BODY).orEmpty()
      postResultNotification(name, body, failed)
      stopForeground(STOP_FOREGROUND_REMOVE)
      stopSelf()
      return START_NOT_STICKY
    }

    val progress = intent?.getIntExtra(EXTRA_PROGRESS, 0) ?: 0
    val notification = buildOngoing(name, progress)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      ServiceCompat.startForeground(
        this,
        ONGOING_NOTIFICATION_ID,
        notification,
        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
      )
    } else {
      @Suppress("DEPRECATION")
      startForeground(ONGOING_NOTIFICATION_ID, notification)
    }
    return START_NOT_STICKY
  }

  private fun buildOngoing(name: String, progress: Int): Notification {
    return NotificationCompat.Builder(this, CHANNEL_ID)
      .setSmallIcon(android.R.drawable.stat_sys_download)
      .setContentTitle("音频导出中")
      .setContentText(name)
      .setProgress(100, progress, false)
      .setOngoing(true)
      .setOnlyAlertOnce(true)
      .setCategory(NotificationCompat.CATEGORY_PROGRESS)
      .build()
  }

  private fun postResultNotification(title: String, body: String, failed: Boolean) {
    val manager = getSystemService(NotificationManager::class.java) ?: return
    val notification = NotificationCompat.Builder(this, CHANNEL_ID)
      .setSmallIcon(
        if (failed) android.R.drawable.stat_notify_error
        else android.R.drawable.stat_sys_download_done,
      )
      .setContentTitle(title)
      .setContentText(body)
      .setStyle(NotificationCompat.BigTextStyle().bigText(body))
      .setAutoCancel(true)
      .setCategory(NotificationCompat.CATEGORY_STATUS)
      .build()
    manager.notify(RESULT_NOTIFICATION_ID, notification)
  }
}
