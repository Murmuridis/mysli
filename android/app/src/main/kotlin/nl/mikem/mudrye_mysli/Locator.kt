package nl.mikem.mudrye_mysli

import android.annotation.SuppressLint
import android.content.Context
import android.location.Geocoder
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.util.Locale

/**
 * Примерное местоположение для погоды во вкладке «Брифинг»
 * (только ACCESS_COARSE_LOCATION — точность до района, без GPS).
 * Название места — встроенным геокодером Android, по-русски.
 */
object Locator {
    @SuppressLint("MissingPermission")
    fun find(ctx: Context, done: (Map<String, Any>?) -> Unit) {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER,
            LocationManager.PASSIVE_PROVIDER).filter {
            try { lm.isProviderEnabled(it) } catch (_: Exception) { false }
        }
        val last = providers.mapNotNull {
            try { lm.getLastKnownLocation(it) } catch (_: Exception) { null }
        }.maxByOrNull { it.time }

        var answered = false
        val main = Handler(Looper.getMainLooper())
        fun answer(loc: Location?) {
            if (answered) return
            answered = true
            if (loc == null) { done(null); return }
            Thread {
                val place = placeName(ctx, loc.latitude, loc.longitude)
                main.post { done(mapOf("lat" to loc.latitude, "lon" to loc.longitude, "place" to place)) }
            }.start()
        }

        // Свежая (до 30 минут) — сразу, иначе попросить новую.
        if (last != null && System.currentTimeMillis() - last.time < 30 * 60 * 1000L) {
            answer(last); return
        }
        val provider = providers.firstOrNull { it != LocationManager.PASSIVE_PROVIDER }
        if (provider == null) { answer(last); return }
        main.postDelayed({ answer(last) }, 15000) // не ждать дольше 15 секунд
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                lm.getCurrentLocation(provider, null, ctx.mainExecutor) { answer(it ?: last) }
            } else {
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(provider, object : LocationListener {
                    override fun onLocationChanged(l: Location) { answer(l) }
                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(p: String?, s: Int, e: android.os.Bundle?) {}
                    override fun onProviderEnabled(p: String) {}
                    override fun onProviderDisabled(p: String) {}
                }, Looper.getMainLooper())
            }
        } catch (_: Exception) {
            answer(last)
        }
    }

    private fun placeName(ctx: Context, lat: Double, lon: Double): String = try {
        @Suppress("DEPRECATION")
        val a = Geocoder(ctx, Locale("ru")).getFromLocation(lat, lon, 1)?.firstOrNull()
        a?.locality ?: a?.subAdminArea ?: a?.adminArea ?: ""
    } catch (_: Exception) {
        ""
    }
}
