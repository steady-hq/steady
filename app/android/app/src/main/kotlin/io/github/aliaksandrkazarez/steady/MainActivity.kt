package io.github.aliaksandrkazarez.steady

import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Health Connect's permission sheet needs a ComponentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // `steady/glance`: publish(json) and store(json) keep the
        // home-screen widget's snapshot (GlanceSnapshot.toJson in
        // steady_core) and redraw it; Android has no redraw budget.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "steady/glance")
            .setMethodCallHandler { call, result ->
                val json = call.arguments as? String
                if ((call.method != "publish" && call.method != "store") || json == null) {
                    result.notImplemented()
                } else {
                    GlanceWidgetProvider.publish(applicationContext, json)
                    result.success(null)
                }
            }
        // `steady/app`: version() answers the installed app's version name
        // and code, which the build sets (app_version.dart); device() the
        // Android version and phone model, for support reports.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "steady/app")
            .setMethodCallHandler { call, result ->
                if (call.method == "device") {
                    result.success(
                        mapOf(
                            "system" to "Android ${Build.VERSION.RELEASE}",
                            "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                        ),
                    )
                } else if (call.method != "version") {
                    result.notImplemented()
                } else {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        @Suppress("DEPRECATION")
                        info.versionCode.toLong()
                    }
                    result.success(mapOf("version" to (info.versionName ?: ""), "build" to code.toString()))
                }
            }
    }
}
