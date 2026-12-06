package com.example.dosca

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import java.util.Locale

class VoiceAlarmService : Service(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var ttsReady = false
    private var isSpeaking = false
    private val pendingQueue = ArrayDeque<QueuedUtterance>()

    private data class QueuedUtterance(
        val text: String,
        val fallbackText: String,
        val languageCode: String,
    )

    private val safetyStopRunnable = Runnable {
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        acquireShortWakeLock()
        tts = TextToSpeech(applicationContext, this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(VoiceAlarmScheduler.EXTRA_TITLE)
            ?.takeIf { it.isNotBlank() }
            ?: "Medicine Voice Reminder"
        val text = intent?.getStringExtra(VoiceAlarmScheduler.EXTRA_TEXT).orEmpty()
        val fallbackText = intent?.getStringExtra(VoiceAlarmScheduler.EXTRA_FALLBACK_TEXT)
            ?.takeIf { it.isNotBlank() }
            ?: text
        val languageCode = intent?.getStringExtra(VoiceAlarmScheduler.EXTRA_LANGUAGE_CODE) ?: "en"

        val notification = buildForegroundNotification(title, text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                FOREGROUND_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(FOREGROUND_NOTIFICATION_ID, notification)
        }

        // Guarantee cleanup even if multiple medicines are queued at 0.75x speed.
        mainHandler.removeCallbacks(safetyStopRunnable)
        mainHandler.postDelayed(safetyStopRunnable, 60_000L)

        if (text.isBlank()) {
            if (!isSpeaking && pendingQueue.isEmpty()) {
                stopSelf()
            }
            return START_NOT_STICKY
        }

        pendingQueue.addLast(QueuedUtterance(text, fallbackText, languageCode))
        if (ttsReady && !isSpeaking) {
            drainQueue()
        }

        return START_NOT_STICKY
    }

    override fun onInit(status: Int) {
        if (status != TextToSpeech.SUCCESS) {
            stopSelf()
            return
        }

        val engine = tts ?: run {
            stopSelf()
            return
        }

        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        engine.setAudioAttributes(audioAttrs)
        engine.setSpeechRate(0.75f)
        engine.setPitch(1.0f)

        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}

            override fun onDone(utteranceId: String?) {
                if (utteranceId == FINAL_UTTERANCE_ID) {
                    mainHandler.post {
                        isSpeaking = false
                        if (pendingQueue.isEmpty()) {
                            stopSelf()
                        } else {
                            drainQueue()
                        }
                    }
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                mainHandler.post {
                    isSpeaking = false
                    if (pendingQueue.isEmpty()) {
                        stopSelf()
                    } else {
                        drainQueue()
                    }
                }
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                mainHandler.post {
                    isSpeaking = false
                    if (pendingQueue.isEmpty()) {
                        stopSelf()
                    } else {
                        drainQueue()
                    }
                }
            }
        })

        ttsReady = true
        mainHandler.post {
            if (!isSpeaking) {
                drainQueue()
            }
        }
    }

    private fun drainQueue() {
        val engine = tts ?: return
        val item = pendingQueue.removeFirstOrNull() ?: run {
            isSpeaking = false
            stopSelf()
            return
        }

        isSpeaking = true
        mainHandler.removeCallbacks(safetyStopRunnable)
        mainHandler.postDelayed(safetyStopRunnable, 60_000L)
        requestAudioFocus()

        val (spokenText, _) = selectBestLocaleAndText(
            engine = engine,
            languageCode = item.languageCode,
            primaryText = item.text,
            fallbackText = item.fallbackText,
        )

        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }

        // Speak twice with a brief pause so the user hears the reminder clearly hands-free.
        engine.speak(spokenText, TextToSpeech.QUEUE_FLUSH, params, FIRST_UTTERANCE_ID)
        engine.playSilentUtterance(900L, TextToSpeech.QUEUE_ADD, PAUSE_UTTERANCE_ID)
        engine.speak(spokenText, TextToSpeech.QUEUE_ADD, params, FINAL_UTTERANCE_ID)
    }

    private fun requestAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .build()
            focusRequest = request
            am.requestAudioFocus(request)
        }
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
            focusRequest = null
        }
    }

    private fun acquireShortWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dosca:VoiceAlarmWakeLock")
        lock.setReferenceCounted(false)
        lock.acquire(65_000L)
        wakeLock = lock
    }

    private fun buildForegroundNotification(title: String, body: String): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Automatic Voice Reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Speaks scheduled medicine reminders aloud automatically."
                setSound(null, null)
            }
            manager.createNotificationChannel(channel)
        }

        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .build()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(safetyStopRunnable)
        abandonAudioFocus()
        runCatching {
            tts?.stop()
            tts?.shutdown()
        }
        tts = null
        runCatching {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        }
        wakeLock = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "dosca_auto_voice_alarm"
        private const val FOREGROUND_NOTIFICATION_ID = 987654
        private const val FIRST_UTTERANCE_ID = "dosca_alarm_first"
        private const val PAUSE_UTTERANCE_ID = "dosca_alarm_pause"
        private const val FINAL_UTTERANCE_ID = "dosca_alarm_final"

        fun selectBestLocaleAndText(
            engine: TextToSpeech,
            languageCode: String,
            primaryText: String,
            fallbackText: String,
        ): Pair<String, Boolean> {
            val candidates = if (languageCode == "bn") {
                listOf(Locale("bn", "BD"), Locale("bn", "IN"), Locale("bn"))
            } else {
                listOf(Locale.US, Locale.UK, Locale.ENGLISH)
            }

            for (locale in candidates) {
                val res = engine.setLanguage(locale)
                if (
                    res != TextToSpeech.LANG_MISSING_DATA &&
                    res != TextToSpeech.LANG_NOT_SUPPORTED
                ) {
                    return primaryText to false
                }
            }

            // If Bangla TTS pack isn't installed on the device, speak English fallback
            // instead of failing silently with no audio.
            engine.setLanguage(Locale.US)
            return fallbackText.ifBlank { primaryText } to (languageCode == "bn")
        }
    }
}
