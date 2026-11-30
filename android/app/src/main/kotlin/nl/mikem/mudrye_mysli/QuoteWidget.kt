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
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Виджеты на рабочий стол: мысль дня в трёх размерах.
 * Берут ту же цитату, что и приложение (их список на 60 дней вперёд
 * приложение сохраняет в Reminders.saveQuotes). Обновляются раз в полчаса,
 * при открытии приложения и после перезагрузки.
 */
open class QuoteWidget : AppWidgetProvider() {
    open val layout: Int get() = R.layout.quote_widget

    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) mgr.updateAppWidget(id, views(ctx, layout, mgr, id))
    }

    /** Размер виджета поменяли — пересчитать квадрат. */
    override fun onAppWidgetOptionsChanged(
        ctx: Context, mgr: AppWidgetManager, id: Int, options: Bundle
    ) {
        mgr.updateAppWidget(id, views(ctx, layout, mgr, id))
    }

    companion object {
        /** Все размеры: класс виджета → его разметка. */
        private val kinds = listOf(
            QuoteWidgetSmall::class.java to R.layout.quote_widget_small,
            QuoteWidget::class.java to R.layout.quote_widget,
            QuoteWidgetLarge::class.java to R.layout.quote_widget_large,
        )

        fun providerFor(size: String): Class<out AppWidgetProvider> = when (size) {
            "small" -> QuoteWidgetSmall::class.java
            "large" -> QuoteWidgetLarge::class.java
            else -> QuoteWidget::class.java
        }

        fun updateAll(ctx: Context) {
            val mgr = AppWidgetManager.getInstance(ctx)
            for ((cls, layout) in kinds) {
                val ids = mgr.getAppWidgetIds(ComponentName(ctx, cls))
                for (id in ids) mgr.updateAppWidget(id, views(ctx, layout, mgr, id))
            }
        }

        /**
         * Маленький и большой виджеты — квадратные, как системные (фото,
         * часы): ячейки рабочего стола обычно выше, чем шире, поэтому
         * карточка ставится по центру ячейки с отступами по краям.
         */
        private fun squareInsets(ctx: Context, mgr: AppWidgetManager, id: Int, v: RemoteViews) {
            val o = mgr.getAppWidgetOptions(id)
            val portrait = ctx.resources.configuration.orientation ==
                Configuration.ORIENTATION_PORTRAIT
            // В портретной ориентации ширина — minWidth, высота — maxHeight.
            val w = if (portrait) o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            else o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
            val h = if (portrait) o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            else o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            if (w <= 0 || h <= 0) return
            val d = ctx.resources.displayMetrics.density
            val side = minOf(w, h)
            val dx = ((w - side) / 2f * d).toInt()
            val dy = ((h - side) / 2f * d).toInt()
            v.setViewPadding(R.id.widget_frame, dx, dy, dx, dy)
        }

        private fun views(
            ctx: Context, layout: Int, mgr: AppWidgetManager? = null, id: Int = 0
        ): RemoteViews {
            val v = RemoteViews(ctx.packageName, layout)
            if (mgr != null && layout != R.layout.quote_widget) squareInsets(ctx, mgr, id, v)
            val q = Reminders.quoteFor(ctx, 0)
            val text = q?.first?.takeIf { it.isNotEmpty() }
                ?: "Откройте «Мудрые мысли», чтобы увидеть мысль дня."
            val author = q?.second ?: ""
            v.setTextViewText(R.id.widget_text, text)
            v.setTextViewText(R.id.widget_author, if (author.isEmpty()) "" else "— $author")
            if (layout == R.layout.quote_widget_large) {
                val date = SimpleDateFormat("d MMMM, EEEE", Locale("ru")).format(Date())
                v.setTextViewText(R.id.widget_date, "МЫСЛЬ ДНЯ · " + date.uppercase(Locale("ru")))
            }
            val open = Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pi = PendingIntent.getActivity(
                ctx, 7, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            v.setOnClickPendingIntent(R.id.widget_root, pi)
            return v
        }
    }
}

/** Маленький виджет 2×2: только цитата и автор. */
class QuoteWidgetSmall : QuoteWidget() {
    override val layout: Int get() = R.layout.quote_widget_small
}

/** Большой виджет 4×4: дата, крупный текст, автор. */
class QuoteWidgetLarge : QuoteWidget() {
    override val layout: Int get() = R.layout.quote_widget_large
}
