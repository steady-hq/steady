package io.github.aliaksandrkazarez.steady

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The channels every Flutter engine of Steady answers: the app's own
 * (MainActivity) and the short-lived one of a background refresh
 * (RefreshJob).
 */
object SteadyChannels {
    /**
     * Registers `steady/glance` and `steady/app` on [messenger].
     * [askNotifications] asks for the notification permission and calls
     * back with the answer; null where no screen can ask (background).
     */
    fun register(
        messenger: BinaryMessenger,
        context: Context,
        askNotifications: ((done: (Boolean) -> Unit) -> Unit)? = null,
    ) {
        registerGlance(messenger, context, askNotifications)
        registerApp(messenger, context)
    }

    /**
     * `steady/glance`:
     * - `publish(json)` and `store(json)` keep the snapshot
     *   (GlanceSnapshot.toJson in steady_core) and redraw the home-screen
     *   and lock-screen widget and the live reading; Android has no
     *   redraw budget, so both redraw;
     * - `liveSupport()`, `liveShow(json)` and `liveEnd()` drive the live
     *   reading (LiveGlanceNotification, live_activity_channel.dart).
     */
    private fun registerGlance(
        messenger: BinaryMessenger,
        context: Context,
        askNotifications: ((done: (Boolean) -> Unit) -> Unit)?,
    ) {
        val app = context.applicationContext
        MethodChannel(messenger, "steady/glance").setMethodCallHandler { call, result ->
            val json = call.arguments as? String
            when (call.method) {
                "publish", "store" -> if (json == null) {
                    result.notImplemented()
                } else {
                    GlanceWidgetProvider.publish(app, json)
                    result.success(null)
                }
                "liveSupport" -> result.success(LiveGlanceNotification.support(app))
                "liveShow" -> {
                    val did = LiveGlanceNotification.show(app, json)
                    val ask = askNotifications
                    if (!LiveGlanceNotification.needsPermission(app) || ask == null) {
                        result.success(did)
                    } else {
                        // Answers once the person has chosen, so the log says what happened.
                        LiveGlanceNotification.markAsked(app)
                        ask { granted ->
                            if (granted) {
                                LiveGlanceNotification.refresh(app)
                                GlanceWidgetProvider.updateAll(app)
                                result.success("started after notifications were allowed")
                            } else {
                                result.success("notifications not allowed")
                            }
                        }
                    }
                }
                "liveEnd" -> {
                    LiveGlanceNotification.end(app)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * `steady/app`: version() answers the installed app's version name and
     * code, which the build sets (app_version.dart); device() the Android
     * version and phone model, for support reports; inFront() whether
     * Steady is open on screen, as Android says.
     */
    private fun registerApp(messenger: BinaryMessenger, context: Context) {
        MethodChannel(messenger, "steady/app").setMethodCallHandler { call, result ->
            when (call.method) {
                "inFront" -> result.success(MainActivity.inFront)
                "device" -> result.success(
                    mapOf(
                        "system" to "Android ${Build.VERSION.RELEASE}",
                        "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                    ),
                )
                "version" -> {
                    val info = context.packageManager.getPackageInfo(context.packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        @Suppress("DEPRECATION")
                        info.versionCode.toLong()
                    }
                    result.success(mapOf("version" to (info.versionName ?: ""), "build" to code.toString()))
                }
                else -> result.notImplemented()
            }
        }
    }
}
