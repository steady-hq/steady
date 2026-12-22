package io.github.aliaksandrkazarez.steady

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min

/**
 * The home-screen widget: the latest reading, its trend and age, and the
 * last three hours, from the snapshot the app publishes over
 * `steady/glance`. Every word and number comes from Dart; this only lays
 * it out. The age line moves on by itself: an alarm redraws the widget at
 * the snapshot's next moment.
 */
class GlanceWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
        scheduleNext(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = draw(context, manager, id)

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_TICK) {
            updateAll(context)
        } else {
            super.onReceive(context, intent)
        }
    }

    companion object {
        private const val PREFS = "steady_glance"
        private const val KEY = "glance"
        private const val ACTION_TICK = "io.github.aliaksandrkazarez.steady.GLANCE_TICK"
        private const val MAX_GAP_MS = 20 * 60 * 1000L

        /** Keeps [json] and redraws the widgets and the live reading. */
        fun publish(context: Context, json: String) {
            store(context, json)
            updateAll(context)
        }

        /** Keeps [json] for the next redraw. */
        fun store(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(KEY, json).commit()
        }

        fun updateAll(context: Context) {
            val ids = widgetIds(context)
            val manager = AppWidgetManager.getInstance(context)
            for (id in ids) draw(context, manager, id)
            LiveGlanceNotification.refresh(context)
            if (ids.isNotEmpty() || LiveGlanceNotification.isOn(context)) scheduleNext(context)
        }

        /** The widgets on the home and lock screens. */
        fun widgetIds(context: Context): IntArray =
            AppWidgetManager.getInstance(context)
                .getAppWidgetIds(ComponentName(context, GlanceWidgetProvider::class.java))

        /** What the live reading shows at [now], from the same snapshot. */
        class LiveView(val title: String, val text: String, val chip: String?, val chart: Bitmap?)

        fun liveView(context: Context, glance: JSONObject?, now: Long): LiveView {
            val m = glance?.let { moment(it, now) }
            val hasValue = glance != null && !glance.isNull("readingTime")
            val age = m?.optString("ageText") ?: "Open Steady to start"
            if (glance == null || !hasValue) return LiveView("Glucose", age, null, null)
            val stale = m?.optBoolean("isStale") ?: glance.optBoolean("isStale")
            val value = "${glance.optString("valueText")} ${glance.optString("unitLabel")}"
            val arrow = if (stale) "" else arrowFor(glance.optString("trend"))
            val title = if (arrow.isEmpty()) value else "$value $arrow"
            val dark = (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
            val palette = Palette(dark)
            val band = if (glance.isNull("band")) null else glance.optString("band")
            val density = context.resources.displayMetrics.density
            val size = (64 * density).toInt()
            val tile = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(tile)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette.background }
            canvas.drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), 12 * density, 12 * density, paint)
            val pad = (8 * density).toInt()
            // The tile is small: fit the scale to the target band and the
            // readings, not the widget's wider chart range.
            val fitted = JSONObject(glance.toString())
            var low = glance.getDouble("targetLow")
            var high = glance.getDouble("targetHigh")
            val points = glance.optJSONArray("last3Hours")
            if (points != null) {
                for (i in 0 until points.length()) {
                    val v = points.getJSONArray(i).getDouble(1)
                    low = min(low, v)
                    high = max(high, v)
                }
            }
            fitted.put("chartLow", low - 10).put("chartHigh", high + 10)
            val curve = chart(fitted, now, size - 2 * pad, size - 2 * pad, density, palette, stale, band)
            canvas.drawBitmap(curve, pad.toFloat(), pad.toFloat(), null)
            val chip = if (stale) null else glance.optString("valueText") + (if (arrow.isEmpty()) "" else arrow)
            return LiveView(title, age, chip, tile)
        }

        private fun arrowFor(trend: String?): String = when (trend) {
            "risingFast" -> "↑"
            "rising" -> "↗"
            "flat" -> "→"
            "falling" -> "↘"
            "fallingFast" -> "↓"
            else -> ""
        }

        fun read(context: Context): JSONObject? = try {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY, null)?.let { JSONObject(it) }
        } catch (e: Exception) {
            null
        }

        /** The moment that holds at [now]: the last one that has started. */
        private fun moment(glance: JSONObject, now: Long): JSONObject? {
            val moments = glance.optJSONArray("moments") ?: return null
            var found: JSONObject? = if (moments.length() > 0) moments.getJSONObject(0) else null
            for (i in 0 until moments.length()) {
                val m = moments.getJSONObject(i)
                if (m.getLong("at") <= now) found = m
            }
            return found
        }

        private fun scheduleNext(context: Context) {
            val glance = read(context) ?: return
            val moments = glance.optJSONArray("moments") ?: return
            val now = System.currentTimeMillis()
            var next: Long? = null
            for (i in 0 until moments.length()) {
                val at = moments.getJSONObject(i).getLong("at")
                if (at > now) {
                    next = at
                    break
                }
            }
            val intent = Intent(context, GlanceWidgetProvider::class.java).setAction(ACTION_TICK)
            val pending = PendingIntent.getBroadcast(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val alarms = context.getSystemService(AlarmManager::class.java)
            alarms.cancel(pending)
            // Inexact: a minute late is fine for "5 min ago".
            if (next != null) alarms.set(AlarmManager.RTC, next, pending)
        }

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val views = RemoteViews(context.packageName, R.layout.glance_widget)
            val glance = read(context)
            val now = System.currentTimeMillis()
            val m = glance?.let { moment(it, now) }
            val hasValue = glance != null && !glance.isNull("readingTime")
            val stale = glance == null || (m?.optBoolean("isStale") ?: glance.optBoolean("isStale"))
            val dark = (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
            val palette = Palette(dark)
            val band = glance?.let { g -> if (g.isNull("band")) null else g.optString("band") }

            views.setTextViewText(R.id.glance_value, glance?.optString("valueText") ?: "--")
            views.setTextColor(R.id.glance_value, if (stale) palette.tertiary else palette.forBand(band))
            views.setTextViewText(R.id.glance_unit, glance?.optString("unitLabel") ?: "")
            views.setTextColor(R.id.glance_unit, palette.tertiary)
            val arrow = if (stale) "" else arrowFor(glance?.optString("trend"))
            views.setTextViewText(R.id.glance_trend, arrow)
            views.setTextColor(R.id.glance_trend, palette.primary)
            views.setViewVisibility(R.id.glance_trend, if (arrow.isEmpty()) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.glance_age, m?.optString("ageText") ?: "Open Steady to start")
            views.setTextColor(R.id.glance_age, if (stale) palette.tertiary else palette.secondary)

            val options = manager.getAppWidgetOptions(id)
            val density = context.resources.displayMetrics.density
            val wDp = max(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 160), 110)
            val hDp = max(options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 160), 110)
            views.setImageViewBitmap(
                R.id.glance_background,
                background((wDp * density).toInt(), (hDp * density).toInt(), density, palette, stale, band),
            )
            if (glance != null && hasValue) {
                views.setImageViewBitmap(
                    R.id.glance_chart,
                    chart(glance, now, ((wDp - 32) * density).toInt(), (44 * density).toInt(), density, palette, stale, band),
                )
                views.setViewVisibility(R.id.glance_chart, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.glance_chart, View.INVISIBLE)
            }
            val spoken = if (hasValue && glance != null) {
                "Glucose ${glance.optString("valueText")} ${glance.optString("unitLabel")}" +
                    (if (stale) "" else ", ${glance.optString("trendLabel")}") +
                    ", ${m?.optString("ageText") ?: ""}"
            } else {
                "Glucose, ${m?.optString("ageText") ?: "no readings yet"}"
            }
            views.setContentDescription(R.id.glance_root, spoken)

            val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (open != null) {
                views.setOnClickPendingIntent(
                    R.id.glance_root,
                    PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE),
                )
            }
            manager.updateAppWidget(id, views)
        }

        /** The ground with Home's corner wash, rounded like other widgets. */
        private fun background(w: Int, h: Int, density: Float, p: Palette, stale: Boolean, band: String?): Bitmap {
            val bmp = Bitmap.createBitmap(max(w, 1), max(h, 1), Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val rect = RectF(0f, 0f, w.toFloat(), h.toFloat())
            val radius = 22 * density
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = p.background }
            canvas.drawRoundRect(rect, radius, radius, paint)
            val (washColor, strength) = p.wash(stale, band)
            val r = max(w, h) * 0.98f
            paint.shader = RadialGradient(
                w * 0.2f, 0f, r,
                intArrayOf(withAlpha(washColor, strength), withAlpha(washColor, strength * 0.35), withAlpha(washColor, 0.0)),
                floatArrayOf(0f, 0.45f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawRoundRect(rect, radius, radius, paint)
            return bmp
        }

        /** The last three hours: target band, curve, a dot on the newest. */
        private fun chart(
            glance: JSONObject, now: Long, w: Int, h: Int, density: Float,
            p: Palette, stale: Boolean, band: String?,
        ): Bitmap {
            val bmp = Bitmap.createBitmap(max(w, 1), max(h, 1), Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val span = 3 * 3600 * 1000L
            val start = now - span
            val low = glance.optDouble("chartLow", glance.getDouble("targetLow"))
            val high = glance.optDouble("chartHigh", glance.getDouble("targetHigh"))
            val range = max(high - low, 1.0)
            fun x(t: Long) = ((t - start).toDouble() / span * w).toFloat()
            fun y(v: Double) = ((high - min(max(v, low), high)) / range * h).toFloat()

            val top = y(glance.getDouble("targetHigh"))
            val bottom = y(glance.getDouble("targetLow"))
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.color = p.bandFill
            canvas.drawRect(0f, top, w.toFloat(), bottom, paint)
            paint.color = p.bandEdge
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 0.5f * density
            paint.pathEffect = DashPathEffect(floatArrayOf(2 * density, 3 * density), 0f)
            canvas.drawLine(0f, top, w.toFloat(), top, paint)
            canvas.drawLine(0f, bottom, w.toFloat(), bottom, paint)

            val points = glance.optJSONArray("last3Hours") ?: return bmp
            val path = Path()
            var previous: Long? = null
            var lastX = 0f
            var lastY = 0f
            for (i in 0 until points.length()) {
                val pt = points.getJSONArray(i)
                val t = pt.getLong(0)
                if (t < start || t > now) continue
                lastX = x(t)
                lastY = y(pt.getDouble(1))
                if (previous != null && t - previous <= MAX_GAP_MS) path.lineTo(lastX, lastY) else path.moveTo(lastX, lastY)
                previous = t
            }
            paint.pathEffect = null
            paint.strokeWidth = 1.6f * density
            paint.strokeCap = Paint.Cap.ROUND
            paint.strokeJoin = Paint.Join.ROUND
            paint.color = if (stale) p.tertiary else withAlpha(p.primary, 0.85)
            canvas.drawPath(path, paint)
            if (previous != null) {
                paint.style = Paint.Style.FILL
                paint.color = if (stale) p.tertiary else p.forBand(band)
                canvas.drawCircle(lastX, lastY, 2.4f * density, paint)
            }
            return bmp
        }

        private fun withAlpha(color: Int, alpha: Double): Int =
            Color.argb((alpha * 255).toInt().coerceIn(0, 255), Color.red(color), Color.green(color), Color.blue(color))
    }

    /** The steady_ui colour tokens (packages/steady_ui/lib/src/tokens/colors.dart). */
    private class Palette(val dark: Boolean) {
        val background = if (dark) 0xFF1C1C1E.toInt() else 0xFFFFFFFF.toInt()
        val primary = if (dark) 0xFFF5F5F7.toInt() else 0xFF000000.toInt()
        val secondary = if (dark) 0xFFAEAEB2.toInt() else 0xFF3C3C43.toInt()
        val tertiary = if (dark) 0xFF8E8E93.toInt() else 0xFF6C6C70.toInt()
        val inRangeAccent = if (dark) 0xFF3DD6A3.toInt() else 0xFF168A62.toInt()
        val bandFill = if (dark) 0x0FFFFFFF else 0x0A000000
        val bandEdge = if (dark) 0x2EFFFFFF else 0x33000000

        fun forBand(band: String?): Int = when (band) {
            "veryLow" -> if (dark) 0xFFC7281E.toInt() else 0xFFA3000F.toInt()
            "low" -> if (dark) 0xFFFF6961.toInt() else 0xFFD70015.toInt()
            "high" -> if (dark) 0xFFFFB340.toInt() else 0xFFC96A00.toInt()
            "veryHigh" -> if (dark) 0xFFD9822B.toInt() else 0xFF8F4A00.toInt()
            else -> primary
        }

        fun wash(stale: Boolean, band: String?): Pair<Int, Double> =
            if (stale || band == null) {
                Pair(primary, if (dark) 0.16 else 0.06)
            } else {
                Pair(if (band == "inRange") inRangeAccent else forBand(band), if (dark) 0.22 else 0.14)
            }
    }
}
