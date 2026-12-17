package com.acho.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Notification
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.acho.app/news_notifications"
    private val newsAction = "com.acho.app.OPEN_NEWS_NOTIFICATION"
    private var newsChannel: MethodChannel? = null
    private var pendingNewsSlug: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        captureNewsIntent(intent)
        newsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "showNews" -> {
                        val slug = call.argument<String>("slug")
                        if (slug.isNullOrBlank()) {
                            result.error("invalid_slug", "Missing news slug", null)
                        } else {
                            try {
                                showNewsNotification(
                                    slug,
                                    call.argument<String>("title").orEmpty(),
                                    call.argument<String>("body").orEmpty(),
                                    call.argument<ByteArray>("image")
                                )
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("notification_failed", e.message, null)
                            }
                        }
                    }
                    "takePendingNewsTap" -> {
                        val slug = pendingNewsSlug
                        pendingNewsSlug = null
                        result.success(slug)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (captureNewsIntent(intent)) newsChannel?.invokeMethod("newsTapped", null)
    }

    private fun captureNewsIntent(intent: Intent?): Boolean {
        if (intent?.action != newsAction) return false
        val slug = intent.getStringExtra("news_slug")
        intent.removeExtra("news_slug")
        intent.action = null
        if (slug.isNullOrBlank()) return false
        pendingNewsSlug = slug
        return true
    }

    private fun showNewsNotification(slug: String, title: String, body: String, image: ByteArray?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            throw SecurityException("Notification permission is disabled")
        }
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "news"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "Car news", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = newsAction
            putExtra("news_slug", slug)
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pendingIntent = PendingIntent.getActivity(
            this, slug.hashCode(), openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
        if (image != null) {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(image, 0, image.size, bounds)
            var sample = 1
            while (bounds.outWidth / sample > 2048 || bounds.outHeight / sample > 2048) sample *= 2
            val bitmap = BitmapFactory.decodeByteArray(
                image, 0, image.size, BitmapFactory.Options().apply { inSampleSize = sample }
            )
            if (bitmap != null) {
                builder.setLargeIcon(bitmap)
                builder.setStyle(Notification.BigPictureStyle().bigPicture(bitmap).bigLargeIcon(null as Bitmap?))
            }
        }
        manager.notify(slug.hashCode(), builder.build())
    }
}
