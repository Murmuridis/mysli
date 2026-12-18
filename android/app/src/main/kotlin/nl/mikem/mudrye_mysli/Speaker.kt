package nl.mikem.mudrye_mysli

import android.content.Context
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/** Озвучка цитаты встроенным синтезатором речи Android. */
object Speaker {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: Pair<String, Boolean>? = null
    @Volatile
    private var lastId = "q0"

    /** stopped | speaking | no_voice */
    @Volatile
    var state = "stopped"
        private set

    fun speak(ctx: Context, text: String, russian: Boolean) {
        val t = tts
        if (t == null) {
            pending = Pair(text, russian)
            state = "speaking"
            tts = TextToSpeech(ctx.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                if (!ready) {
                    state = "no_voice"
                    return@TextToSpeech
                }
                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) { state = "speaking" }
                    override fun onDone(id: String?) { if (id == lastId) state = "stopped" }
                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) { state = "stopped" }
                })
                pending?.let { say(it.first, it.second) }
                pending = null
            }
            return
        }
        if (!ready) {
            pending = Pair(text, russian)
            return
        }
        say(text, russian)
    }

    private fun say(text: String, russian: Boolean) {
        val t = tts ?: return
        val loc = if (russian) Locale("ru", "RU") else Locale.US
        val r = t.setLanguage(loc)
        if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) {
            state = "no_voice"
            return
        }
        t.setSpeechRate(0.92f)
        state = "speaking"
        // Длинный текст (брифинг) — по абзацам: у синтезатора есть предел длины.
        val max = (TextToSpeech.getMaxSpeechInputLength() - 100).coerceAtLeast(500)
        val parts = text.split("\n\n").flatMap { it.chunked(max) }.filter { it.isNotBlank() }
        lastId = "q${parts.size - 1}"
        parts.forEachIndexed { i, p ->
            t.speak(p, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "q$i")
        }
    }

    fun stop() {
        tts?.stop()
        state = "stopped"
    }
}
