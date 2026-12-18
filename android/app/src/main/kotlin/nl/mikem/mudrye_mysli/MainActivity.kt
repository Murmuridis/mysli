package nl.mikem.mudrye_mysli

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Мостик к Android для lib/native.dart:
 *  - «Поделиться» текстом и картинкой, открытие ссылок;
 *  - ежедневное напоминание (Reminders.kt);
 *  - резервная копия (MediaFiles.kt).
 * Сделано без сторонних плагинов, чтобы сборка не зависела от их версий.
 */
class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null
    private var pendingLocation: MethodChannel.Result? = null

    /** Запуск из уведомления брифинга: сразу читать вслух. */
    private var autoplay = false

    private fun readIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(BriefReminder.EXTRA_AUTOPLAY, false) == true) {
            autoplay = true
            intent.removeExtra(BriefReminder.EXTRA_AUTOPLAY)
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        readIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readIntent(intent)
    }

    /** Ожидание ответа от системного окна выбора/сохранения файла. */
    private var pendingActivity: MethodChannel.Result? = null
    private var pendingKind = ""

    private fun startForResult(intent: Intent, code: Int, kind: String, result: MethodChannel.Result) {
        pendingActivity?.success(null)
        pendingActivity = result
        pendingKind = kind
        try {
            startActivityForResult(intent, code)
        } catch (_: Exception) {
            pendingActivity = null
            result.success(null)
        }
    }

    /** Тяжёлую работу с файлами — не в главном потоке. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            val r = try {
                work()
            } catch (e: Exception) {
                null
            }
            runOnUiThread { result.success(r) }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mysli/native")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "share" -> {
                        val text = call.arguments as? String ?: ""
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        try {
                            startActivity(Intent.createChooser(send, "Поделиться цитатой"))
                        } catch (_: Exception) {
                        }
                        result.success(null)
                    }

                    "shareImage" -> {
                        val png = call.argument<ByteArray>("png")
                        val text = call.argument<String>("text") ?: ""
                        if (png == null) {
                            result.success(false)
                        } else {
                            try {
                                val uri = CardImages.save(this, png)
                                val send = Intent(Intent.ACTION_SEND).apply {
                                    type = "image/png"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    putExtra(Intent.EXTRA_TEXT, text)
                                    clipData = android.content.ClipData.newRawUri("", uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(Intent.createChooser(send, "Поделиться открыткой"))
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    "appVersion" -> {
                        try {
                            val pi = packageManager.getPackageInfo(packageName, 0)
                            val code = if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode
                            else @Suppress("DEPRECATION") pi.versionCode.toLong()
                            result.success(mapOf("name" to (pi.versionName ?: ""), "code" to code))
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    // Папка для скачанного обновления (старые файлы удаляются).
                    "updateDir" -> {
                        try {
                            val d = File(cacheDir, "updates")
                            d.mkdirs()
                            d.listFiles()?.forEach { it.delete() }
                            result.success(d.absolutePath)
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    // ok | permission | error
                    "installApk" -> {
                        val f = File(call.arguments as? String ?: "")
                        if (!f.exists()) {
                            result.success("error")
                        } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                            try {
                                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")))
                            } catch (_: Exception) {
                            }
                            result.success("permission")
                        } else {
                            try {
                                val uri = FileProvider.getUriForFile(this, "$packageName.apk", f)
                                val i = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(i)
                                result.success("ok")
                            } catch (_: Exception) {
                                result.success("error")
                            }
                        }
                    }

                    "openUrl" -> {
                        val url = call.arguments as? String ?: ""
                        try {
                            val i = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.success(false)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "notificationsEnabled" -> result.success(Reminders.notificationsAllowed(this))

                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED
                        ) {
                            pendingPermission?.success(false)
                            pendingPermission = result
                            requestPermissions(arrayOf(PERMISSION), REQUEST_CODE)
                        } else {
                            result.success(Reminders.notificationsAllowed(this))
                        }
                    }

                    // Примерное местоположение для погоды в «Брифинге»: {lat, lon, place} или null.
                    "location" -> {
                        if (checkSelfPermission(LOCATION) == PackageManager.PERMISSION_GRANTED) {
                            Locator.find(this) { result.success(it) }
                        } else if (call.arguments == true) {
                            pendingLocation?.success(null)
                            pendingLocation = result
                            requestPermissions(arrayOf(LOCATION), REQ_LOCATION)
                        } else {
                            result.success(null)
                        }
                    }

                    // Утреннее напоминание о брифинге: {on, minute, auto}.
                    "scheduleBrief" -> {
                        val a = call.arguments as? Map<*, *>
                        BriefReminder.save(
                            this,
                            a?.get("on") == true,
                            (a?.get("minute") as? Number)?.toInt() ?: 420,
                            a?.get("auto") == true
                        )
                        result.success(null)
                    }

                    // Запущены из уведомления с «читать вслух»? Флаг сбрасывается.
                    "consumeAutoplay" -> {
                        val v = autoplay
                        autoplay = false
                        result.success(v)
                    }

                    "saveQuotes" -> {
                        Reminders.saveQuotes(this, call.arguments as? String ?: "{}")
                        QuoteWidget.updateAll(this)
                        result.success(null)
                    }

                    "saveMorning" -> {
                        MorningWidget.saveWeather(this, call.arguments as? String ?: "")
                        result.success(null)
                    }

                    "scheduleReminder" -> {
                        val times = (call.arguments as? List<*>)
                            ?.mapNotNull { (it as? Number)?.toInt() } ?: emptyList()
                        Reminders.save(this, times)
                        Reminders.schedule(this)
                        result.success(null)
                    }

                    "cancelReminder" -> {
                        Reminders.disable(this)
                        result.success(null)
                    }

                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val ru = call.argument<Boolean>("ru") ?: true
                        Speaker.speak(this, text, ru)
                        result.success(null)
                    }

                    "speakStop" -> {
                        Speaker.stop()
                        result.success(null)
                    }

                    "speakState" -> result.success(Speaker.state)

                    "widgetSupported" -> result.success(
                        Build.VERSION.SDK_INT >= 26 &&
                            android.appwidget.AppWidgetManager.getInstance(this)
                                .isRequestPinAppWidgetSupported
                    )

                    "pinWidget" -> {
                        var ok = false
                        if (Build.VERSION.SDK_INT >= 26) {
                            val mgr = android.appwidget.AppWidgetManager.getInstance(this)
                            if (mgr.isRequestPinAppWidgetSupported) {
                                val size = call.arguments as? String ?: "medium"
                                ok = mgr.requestPinAppWidget(
                                    android.content.ComponentName(
                                        this,
                                        MorningWidget.providerFor(size) ?: QuoteWidget.providerFor(size)
                                    ),
                                    null, null
                                )
                            }
                        }
                        result.success(ok)
                    }

                    "createDocument" -> {
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime") ?: "application/zip"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "backup.zip")
                        }
                        startForResult(i, REQ_DOC, "", result)
                    }

                    "openDocument" -> {
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        startForResult(i, REQ_DOC, "", result)
                    }

                    "writeBackup" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        val db = call.argument<String>("db") ?: ""
                        background(result) { Backup.write(this, uri, db) ?: "" }
                    }

                    "checkBackup" -> {
                        val uri = call.arguments as? String ?: ""
                        background(result) { Backup.check(this, uri) }
                    }

                    "restoreBackup" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        val db = call.argument<String>("db") ?: ""
                        background(result) { Backup.restore(this, uri, db) ?: "" }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_DOC) return
        val result = pendingActivity ?: return
        pendingActivity = null
        if (resultCode != android.app.Activity.RESULT_OK || data == null) {
            result.success(null)
            return
        }
        result.success(data.data?.toString())
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermission?.success(granted)
            pendingPermission = null
        }
        if (requestCode == REQ_LOCATION) {
            val r = pendingLocation ?: return
            pendingLocation = null
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                Locator.find(this) { r.success(it) }
            } else {
                r.success(null)
            }
        }
    }

    companion object {
        private const val PERMISSION = "android.permission.POST_NOTIFICATIONS"
        private const val REQUEST_CODE = 4711
        private const val REQ_DOC = 4802
        private const val LOCATION = "android.permission.ACCESS_COARSE_LOCATION"
        private const val REQ_LOCATION = 4903
    }
}
