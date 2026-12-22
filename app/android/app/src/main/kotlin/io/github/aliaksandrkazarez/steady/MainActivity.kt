package io.github.aliaksandrkazarez.steady

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Health Connect's permission sheet needs a ComponentActivity.
class MainActivity : FlutterFragmentActivity() {
    private var notificationsAnswer: ((Boolean) -> Unit)? = null
    private var healthLauncher: ActivityResultLauncher<Set<String>>? = null
    private var healthAnswer: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Registered before the activity starts, as Android requires.
        healthLauncher = registerForActivityResult(
            PermissionController.createRequestPermissionResultContract(),
        ) { granted ->
            val answer = healthAnswer
            healthAnswer = null
            answer?.success(granted.toList())
        }
        super.onCreate(savedInstanceState)
        RefreshJob.schedule(applicationContext)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SteadyChannels.register(messenger, applicationContext, ::askNotifications)
        RefreshJob.mainChannel = MethodChannel(messenger, RefreshJob.CHANNEL)
        registerHealth(MethodChannel(messenger, "steady/health"))
    }

    override fun onResume() {
        super.onResume()
        inFront = true
    }

    override fun onPause() {
        inFront = false
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        RefreshJob.mainChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * `steady/health` on Android:
     * - `requestPermissions(list)` asks Health Connect for the given
     *   permissions in one sheet and answers those granted. Reading older
     *   history and reading in the background are dropped where this
     *   Health Connect lacks them;
     * - `openHealthAccess()` opens Health Connect's page for apps' access
     *   and answers whether it could.
     */
    private fun registerHealth(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> {
                    val launcher = healthLauncher
                    val asked = (call.arguments as? List<*>)?.filterIsInstance<String>()
                    if (launcher == null || asked == null || healthAnswer != null) {
                        result.success(emptyList<String>())
                    } else {
                        healthAnswer = result
                        try {
                            launcher.launch(supported(asked).toSet())
                        } catch (e: Exception) {
                            healthAnswer = null
                            result.error("failed", e.message, null)
                        }
                    }
                }
                "openHealthAccess" -> result.success(openHealthAccess())
                else -> result.notImplemented()
            }
        }
    }

    private fun supported(asked: List<String>): List<String> {
        val features = try {
            HealthConnectClient.getOrCreate(this).features
        } catch (e: Exception) {
            null
        }
        fun has(feature: Int) = features?.getFeatureStatus(feature) ==
            HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
        return asked.filter {
            when (it) {
                HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY ->
                    has(HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_HISTORY)
                HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND ->
                    has(HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND)
                else -> true
            }
        }
    }

    /**
     * Health Connect's own settings, where "App permissions" lists Steady
     * (MANAGE_HEALTH_PERMISSIONS, straight to Steady's page, is for the
     * system only); its data page where those settings are missing.
     */
    private fun openHealthAccess(): Boolean {
        val intents = listOf(
            Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS),
            HealthConnectClient.getHealthConnectManageDataIntent(this),
        )
        for (intent in intents) {
            try {
                startActivity(intent)
                return true
            } catch (e: ActivityNotFoundException) {
                continue
            } catch (e: SecurityException) {
                continue
            }
        }
        return false
    }

    private fun askNotifications(done: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            done(true)
            return
        }
        notificationsAnswer = done
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code != NOTIFICATIONS) return
        val done = notificationsAnswer ?: return
        notificationsAnswer = null
        done(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    companion object {
        private const val NOTIFICATIONS = 41

        /** Whether Steady is open on screen, as Android says. */
        @Volatile
        var inFront = false
            private set
    }
}
