package io.github.aliaksandrkazarez.steady

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Health Connect's privacy policy link for Steady. Shows nothing itself: it
 * opens the policy, the same page the app and its store listing link, in
 * the browser; without a browser it opens Steady, which links it in
 * Settings.
 */
class PrivacyPolicyActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PRIVACY_POLICY)))
        } catch (e: ActivityNotFoundException) {
            startActivity(Intent(this, MainActivity::class.java))
        }
        finish()
    }

    companion object {
        /** The same address as `SteadyLinks.privacy` in lib/app/links.dart. */
        const val PRIVACY_POLICY = "https://steady-hq.github.io/steady/privacy/"
    }
}
