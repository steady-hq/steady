package io.github.aliaksandrkazarez.steady

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import org.json.JSONObject

/**
 * The live reading: a quiet, ongoing notification with the latest
 * reading, its trend and the last three hours, the Android counterpart
 * of the iOS Live Activity. It never makes a sound or vibrates; it only
 * sits in the shade, on the lock screen and, where Android promotes it
 * (Android 16 and later), as a chip in the status bar.
 *
 * Dart decides when it shows (LiveActivityKeeper in steady_features,
 * live_activity_channel.dart); this only lays out the snapshot it is
 * given. Every new snapshot (GlanceWidgetProvider.publish) and every
 * widget tick redraws it while it is on, also during background
 * refreshes (RefreshJob).
 */
object LiveGlanceNotification {
    private const val PREFS = "steady_live"
    private const val KEY_ON = "on"
    private const val KEY_ASKED = "askedNotifications"
    private const val CHANNEL = "live"
    private const val ID = 1

    /** `available`, `turnedOff` (notifications off for Steady) or `unsupported`. */
    fun support(context: Context): String {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (needsPermission(context)) {
            // Not asked yet: turning the switch on asks.
            val asked = prefs(context).getBoolean(KEY_ASKED, false)
            return if (asked) "turnedOff" else "available"
        }
        if (!manager.areNotificationsEnabled()) return "turnedOff"
        val channel = manager.getNotificationChannel(CHANNEL)
        if (channel != null && channel.importance == NotificationManager.IMPORTANCE_NONE) return "turnedOff"
        return "available"
    }

    /** Android 13 and later ask before an app may post notifications. */
    fun needsPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED

    fun markAsked(context: Context) {
        prefs(context).edit().putBoolean(KEY_ASKED, true).apply()
    }

    fun isOn(context: Context): Boolean = prefs(context).getBoolean(KEY_ON, false)

    /** Shows [json] and keeps the view on; answers what it did, for the log. */
    fun show(context: Context, json: String?): String {
        val was = isOn(context)
        prefs(context).edit().putBoolean(KEY_ON, true).apply()
        if (json != null) GlanceWidgetProvider.store(context, json)
        if (needsPermission(context)) return "waiting for notifications"
        post(context)
        return if (was) "updated" else "started"
    }

    fun end(context: Context) {
        prefs(context).edit().putBoolean(KEY_ON, false).apply()
        context.getSystemService(NotificationManager::class.java).cancel(ID)
    }

    /** Redraws the view from the stored snapshot, if it is on. */
    fun refresh(context: Context) {
        if (isOn(context) && !needsPermission(context)) post(context)
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun ensureChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL) != null) return
        // Default importance so it shows on the lock screen (Android hides
        // low-importance "silent" notifications there), with no sound and
        // no vibration; only high importance pops up over other apps.
        val channel = NotificationChannel(CHANNEL, "Live reading", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Your latest reading on the lock screen. Never makes a sound."
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun post(context: Context) {
        ensureChannel(context)
        val glance = GlanceWidgetProvider.read(context)
        val now = System.currentTimeMillis()
        val view = GlanceWidgetProvider.liveView(context, glance, now)
        val dark = (context.resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

        val builder = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_steady)
            .setContentTitle(view.title)
            .setContentText(view.text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
        if (view.chart != null) builder.setLargeIcon(view.chart)
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (open != null) {
            builder.setContentIntent(PendingIntent.getActivity(context, 1, open, PendingIntent.FLAG_IMMUTABLE))
        }
        if (Build.VERSION.SDK_INT >= 36) {
            // Android 16: a Live Update, with the value as the status bar chip.
            builder.extras.putBoolean(EXTRA_REQUEST_PROMOTED_ONGOING, true)
            if (view.chip != null) builder.setShortCriticalText(view.chip)
        }
        builder.setColor(if (dark) 0xFFF5F5F7.toInt() else 0xFF000000.toInt())
        context.getSystemService(NotificationManager::class.java).notify(ID, builder.build())
    }

    /** Notification.EXTRA_REQUEST_PROMOTED_ONGOING (API 36). */
    private const val EXTRA_REQUEST_PROMOTED_ONGOING = "android.requestPromotedOngoing"
}
