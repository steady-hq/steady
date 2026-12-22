package io.github.aliaksandrkazarez.steady

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps the widgets and the live reading fresh while Steady is closed,
 * the Android counterpart of BackgroundWake in AppDelegate.swift: about
 * every 15 minutes (Android decides; it may wait longer to save battery)
 * it syncs the active source once and publishes a new snapshot.
 *
 * With the app's own engine alive it asks that engine (`refresh` on
 * `steady/background`); otherwise it runs the Dart entry point
 * `backgroundRefresh` (main.dart) in a short-lived engine with no screen,
 * which calls `done` back. It does nothing while no widget is placed and
 * the live reading is off.
 */
class RefreshJob : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null
    private var started = 0L

    override fun onStartJob(params: JobParameters): Boolean {
        if (GlanceWidgetProvider.widgetIds(this).isEmpty() && !LiveGlanceNotification.isOn(this)) {
            return false
        }
        this.params = params
        started = System.currentTimeMillis()
        main.postDelayed({ finish("time limit") }, TIME_LIMIT_MS)
        val appChannel = mainChannel
        if (appChannel != null) {
            val args = mapOf("inFront" to MainActivity.inFront, "reason" to "job")
            appChannel.invokeMethod("refresh", args, object : MethodChannel.Result {
                override fun success(result: Any?) = finish("app engine")
                override fun error(code: String, message: String?, details: Any?) = finish("app engine error $code")
                override fun notImplemented() = finish("app engine without handler")
            })
        } else {
            runHeadless()
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        Log.i(TAG, "background refresh stopped by Android")
        this.params = null
        main.removeCallbacksAndMessages(null)
        endEngine()
        return true
    }

    private fun runHeadless() {
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            // Registers the app's plugins itself.
            val e = FlutterEngine(applicationContext)
            engine = e
            SteadyChannels.register(e.dartExecutor.binaryMessenger, applicationContext)
            MethodChannel(e.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
                result.success(null)
                if (call.method == "done") finish("background engine")
            }
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundRefresh"),
            )
        } catch (t: Throwable) {
            Log.w(TAG, "background refresh failed to start: $t")
            finish("failed to start")
        }
    }

    private fun finish(how: String) {
        val p = params ?: return
        params = null
        Log.i(TAG, "background refresh done ($how) in ${System.currentTimeMillis() - started} ms")
        main.removeCallbacksAndMessages(null)
        endEngine()
        jobFinished(p, false)
    }

    private fun endEngine() {
        engine?.destroy()
        engine = null
    }

    companion object {
        const val CHANNEL = "steady/background"
        private const val TAG = "Steady"
        private const val JOB_ID = 2700
        private const val INTERVAL_MS = 15 * 60 * 1000L
        private const val TIME_LIMIT_MS = 25_000L

        /** The app engine's `steady/background` channel while it runs. */
        @Volatile
        var mainChannel: MethodChannel? = null

        /** Asks Android for the periodic refresh, once; kept across restarts. */
        fun schedule(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(JOB_ID) != null) return
            val job = JobInfo.Builder(JOB_ID, ComponentName(context, RefreshJob::class.java))
                .setPeriodic(INTERVAL_MS)
                .setPersisted(true)
                .build()
            scheduler.schedule(job)
        }
    }
}
