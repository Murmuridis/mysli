package nl.mikem.mudrye_mysli

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/**
 * Утреннее напоминание о брифинге (отдельно от напоминаний с цитатами).
 * Будильник срабатывает каждый день в заданное время; в уведомлении есть
 * кнопка «Слушать» — она открывает приложение и сразу включает чтение вслух.
 * Если в настройках включено автоматическое чтение, то же делает и нажатие
 * на само уведомление.
 */
object BriefReminder {
    private const val PREFS = "mysli_brief"
    private const val CHANNEL = "morning_brief"
    private const val NOTIFICATION_ID = 1101
    const val ACTION_FIRE = "nl.mikem.mudrye_mysli.BRIEF"
    const val EXTRA_AUTOPLAY = "brief_autoplay"

    /** minute — минуты от полуночи; auto — читать вслух при нажатии на уведомление. */
    fun save(ctx: Context, on: Boolean, minute: Int, auto: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("on", on).putInt("minute", minute).putBoolean("auto", auto).apply()
        schedule(ctx)
    }

    private fun alarmManager(ctx: Context) =
        ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun pendingIntent(ctx: Context): PendingIntent {
        val i = Intent(ctx, BriefReceiver::class.java).setAction(ACTION_FIRE)
        return PendingIntent.getBroadcast(
            ctx, NOTIFICATION_ID, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun schedule(ctx: Context) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val am = alarmManager(ctx)
        val pi = pendingIntent(ctx)
        if (!prefs.getBoolean("on", false)) {
            am.cancel(pi)
            return
        }
        val m = prefs.getInt("minute", 7 * 60)
        val now = Calendar.getInstance()
        val next = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, m / 60)
            set(Calendar.MINUTE, m % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (!after(now)) add(Calendar.DAY_OF_YEAR, 1)
        }
        try {
            when {
                Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms() ->
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pi)
                else -> am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pi)
            }
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pi)
        }
    }

    private fun open(ctx: Context, autoplay: Boolean, code: Int): PendingIntent {
        val i = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra(EXTRA_AUTOPLAY, autoplay)
        return PendingIntent.getActivity(
            ctx, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun show(ctx: Context) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean("on", false) || !Reminders.notificationsAllowed(ctx)) return
        val auto = prefs.getBoolean("auto", false)
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(CHANNEL, "Утренний брифинг", NotificationManager.IMPORTANCE_DEFAULT)
            ch.description = "Каждое утро: погода, новости, факты, советы"
            nm.createNotificationChannel(ch)
        }
        val text = "Доброе утро, Бася и Мурочка! Погода, новости, факты для разговора и мысль дня."
        val b = Reminders.newBuilder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_brief)
            .setContentTitle("МурДень: брифинг готов")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(open(ctx, auto, 1))
            .setAutoCancel(true)
        @Suppress("DEPRECATION")
        b.addAction(android.R.drawable.ic_lock_silent_mode_off, "Слушать", open(ctx, true, 2))
        if (Build.VERSION.SDK_INT >= 21) b.setColor(0xFFA6492B.toInt())
        try {
            nm.notify(NOTIFICATION_ID, b.build())
        } catch (_: SecurityException) {
        }
    }
}

class BriefReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == BriefReminder.ACTION_FIRE) BriefReminder.show(context)
        BriefReminder.schedule(context)
    }
}
