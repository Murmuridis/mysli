package nl.mikem.mudrye_mysli

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import android.widget.RemoteViews
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Виджеты «Утро для двоих»: приветствие, погода и новости дня.
 * Два оформления («Тёплый чай» и «Газета») и два размера (2×2 и 4×2).
 * Выпуск виджет берёт с GitHub сам, погоду присылает приложение,
 * когда её загрузит.
 */
abstract class MorningWidget(private val layout: Int, private val paper: Boolean) :
    AppWidgetProvider() {

    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, views(ctx, layout, paper, mgr, id))
        val pending = goAsync()
        Thread {
            try {
                refresh(ctx)
                for (id in ids) mgr.updateAppWidget(id, views(ctx, layout, paper, mgr, id))
            } catch (_: Exception) {
            } finally {
                pending.finish()
            }
        }.start()
    }

    override fun onAppWidgetOptionsChanged(
        ctx: Context, mgr: AppWidgetManager, id: Int, options: Bundle
    ) {
        mgr.updateAppWidget(id, views(ctx, layout, paper, mgr, id))
    }

    companion object {
        private const val PREFS = "morning_widget"
        private const val URL_TODAY =
            "https://raw.githubusercontent.com/Murmuridis/mysli/main/briefing/today.json"

        private val kinds = listOf(
            Triple(MorningTeaSmall::class.java, R.layout.morning_tea_small, false),
            Triple(MorningTeaWide::class.java, R.layout.morning_tea_wide, false),
            Triple(MorningPaperSmall::class.java, R.layout.morning_paper_small, true),
            Triple(MorningPaperWide::class.java, R.layout.morning_paper_wide, true),
        )

        fun providerFor(id: String): Class<out AppWidgetProvider>? = when (id) {
            "tea_small" -> MorningTeaSmall::class.java
            "tea_wide" -> MorningTeaWide::class.java
            "paper_small" -> MorningPaperSmall::class.java
            "paper_wide" -> MorningPaperWide::class.java
            else -> null
        }

        /** Приложение прислало погоду одной строкой. */
        fun saveWeather(ctx: Context, line: String) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("weather", line).apply()
            updateAll(ctx)
        }

        fun updateAll(ctx: Context) {
            val mgr = AppWidgetManager.getInstance(ctx)
            for ((cls, layout, paper) in kinds) {
                for (id in mgr.getAppWidgetIds(ComponentName(ctx, cls)))
                    mgr.updateAppWidget(id, views(ctx, layout, paper, mgr, id))
            }
        }

        private fun refresh(ctx: Context) {
            val c = URL("$URL_TODAY?t=${System.currentTimeMillis() / 300000}")
                .openConnection() as HttpURLConnection
            c.connectTimeout = 10000
            c.readTimeout = 15000
            c.setRequestProperty("Cache-Control", "no-cache")
            try {
                if (c.responseCode != 200) return
                val j = JSONObject(c.inputStream.bufferedReader().readText())
                val e = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                e.putString("date", j.optString("date"))
                e.putString("weekday", j.optString("weekday"))
                e.putString("greeting", j.optString("greeting"))
                val news = j.optJSONArray("news")
                for (i in 0 until 2) {
                    val n = news?.optJSONObject(i)
                    e.putString("n${i}t", n?.optString("title") ?: "")
                    e.putString("n${i}s", n?.optString("source") ?: "")
                }
                e.apply()
            } finally {
                c.disconnect()
            }
        }

        private fun months(m: Int) = arrayOf(
            "января", "февраля", "марта", "апреля", "мая", "июня",
            "июля", "августа", "сентября", "октября", "ноября", "декабря"
        )[m - 1]

        private fun squareInsets(ctx: Context, mgr: AppWidgetManager, id: Int, v: RemoteViews) {
            val o = mgr.getAppWidgetOptions(id)
            val portrait = ctx.resources.configuration.orientation ==
                Configuration.ORIENTATION_PORTRAIT
            val w = if (portrait) o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            else o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
            val h = if (portrait) o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            else o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            if (w <= 0 || h <= 0) return
            val d = ctx.resources.displayMetrics.density
            val side = minOf(w, h)
            val dx = ((w - side) / 2f * d).toInt()
            val dy = ((h - side) / 2f * d).toInt()
            v.setViewPadding(R.id.m_frame, dx, dy, dx, dy)
        }

        private fun views(
            ctx: Context, layout: Int, paper: Boolean, mgr: AppWidgetManager, id: Int
        ): RemoteViews {
            val v = RemoteViews(ctx.packageName, layout)
            val small = layout == R.layout.morning_tea_small ||
                layout == R.layout.morning_paper_small
            if (small) squareInsets(ctx, mgr, id, v)
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

            var greet = p.getString("greeting", "") ?: ""
            greet = if (greet.isEmpty()) "Бася и Мурочка, доброе утро!"
            else greet.substringBefore('!', greet).let { if (it.length < greet.length) "$it!" else it }
            v.setTextViewText(R.id.m_greet, greet)
            v.setTextViewText(
                R.id.m_weather,
                (p.getString("weather", "") ?: "").ifEmpty { "Погоду покажет приложение" }
            )
            val t0 = p.getString("n0t", "") ?: ""
            v.setTextViewText(
                R.id.m_news1,
                t0.ifEmpty { "Откройте «МурДень», чтобы увидеть новости дня." }
            )
            if (!small) v.setTextViewText(R.id.m_news2, p.getString("n1t", "") ?: "")
            v.setTextViewText(R.id.m_src, p.getString("n0s", "") ?: "")
            if (paper) {
                val cal = java.util.Calendar.getInstance()
                val wd = (p.getString("weekday", "") ?: "").uppercase()
                v.setTextViewText(
                    R.id.m_head,
                    "МУРДЕНЬ · ${if (wd.isEmpty()) "" else "$wd, "}" +
                        "${cal.get(java.util.Calendar.DAY_OF_MONTH)} " +
                        months(cal.get(java.util.Calendar.MONTH) + 1).uppercase()
                )
            }
            val open = Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pi = PendingIntent.getActivity(
                ctx, 8, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            v.setOnClickPendingIntent(R.id.m_root, pi)
            return v
        }
    }
}

class MorningTeaSmall : MorningWidget(R.layout.morning_tea_small, false)
class MorningTeaWide : MorningWidget(R.layout.morning_tea_wide, false)
class MorningPaperSmall : MorningWidget(R.layout.morning_paper_small, true)
class MorningPaperWide : MorningWidget(R.layout.morning_paper_wide, true)
