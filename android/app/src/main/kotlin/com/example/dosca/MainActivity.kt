package com.example.dosca

import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Bundle
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private var inAppTts: TextToSpeech? = null
    private var ttsInitialized = false
    private var pendingSpeak: PendingSpeakRequest? = null

    private data class PendingSpeakRequest(
        val text: String,
        val fallbackText: String,
        val languageCode: String,
        val result: MethodChannel.Result,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        inAppTts = TextToSpeech(applicationContext, this)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            VOICE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "speakNow" -> {
                    val text = call.argument<String>("text").orEmpty()
                    val fallbackText = call.argument<String>("fallbackText") ?: text
                    val languageCode = call.argument<String>("languageCode") ?: "en"
                    if (text.isBlank()) {
                        result.success(mapOf("ok" to false, "usedFallback" to false))
                        return@setMethodCallHandler
                    }
                    if (ttsInitialized) {
                        speakImmediately(text, fallbackText, languageCode, result)
                    } else {
                        pendingSpeak?.result?.success(mapOf("ok" to false, "usedFallback" to false))
                        pendingSpeak = PendingSpeakRequest(text, fallbackText, languageCode, result)
                        if (inAppTts == null) {
                            inAppTts = TextToSpeech(applicationContext, this)
                        }
                    }
                }

                "stopSpeaking" -> {
                    inAppTts?.stop()
                    result.success(true)
                }

                "scheduleVoiceAlarm" -> {
                    val id = call.argument<Int>("id") ?: -1
                    val hour = call.argument<Int>("hour") ?: -1
                    val minute = call.argument<Int>("minute") ?: -1
                    val text = call.argument<String>("text").orEmpty()
                    val fallbackText = call.argument<String>("fallbackText") ?: text
                    val languageCode = call.argument<String>("languageCode") ?: "en"
                    val title = call.argument<String>("title") ?: "Medicine Reminder"

                    if (id < 0 || hour !in 0..23 || minute !in 0..59 || text.isBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }

                    VoiceAlarmScheduler.scheduleDaily(
                        applicationContext,
                        VoiceAlarmSpec(
                            id = id,
                            hour = hour,
                            minute = minute,
                            text = text,
                            fallbackText = fallbackText,
                            languageCode = languageCode,
                            title = title,
                        ),
                    )
                    result.success(true)
                }

                "cancelVoiceAlarm" -> {
                    val id = call.argument<Int>("id") ?: -1
                    if (id >= 0) {
                        VoiceAlarmScheduler.cancel(applicationContext, id)
                    }
                    result.success(true)
                }

                "cancelAllVoiceAlarms" -> {
                    VoiceAlarmScheduler.cancelAll(applicationContext)
                    result.success(true)
                }

                "canScheduleExactAlarms" -> {
                    result.success(VoiceAlarmScheduler.canScheduleExactAlarms(applicationContext))
                }

                "openTtsSettings" -> {
                    val intent = Intent("com.android.settings.TTS_SETTINGS").apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    runCatching { startActivity(intent) }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            inAppTts?.apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                setSpeechRate(0.75f)
                setPitch(1.0f)
            }
            ttsInitialized = true
            val queued = pendingSpeak
            pendingSpeak = null
            if (queued != null) {
                speakImmediately(queued.text, queued.fallbackText, queued.languageCode, queued.result)
            }
        } else {
            ttsInitialized = false
            val queued = pendingSpeak
            pendingSpeak = null
            queued?.result?.success(mapOf("ok" to false, "usedFallback" to false))
        }
    }

    private fun speakImmediately(
        text: String,
        fallbackText: String,
        languageCode: String,
        result: MethodChannel.Result,
    ) {
        val engine = inAppTts
        if (engine == null) {
            result.success(mapOf("ok" to false, "usedFallback" to false))
            return
        }

        val (spokenText, usedFallback) = VoiceAlarmService.selectBestLocaleAndText(
            engine = engine,
            languageCode = languageCode,
            primaryText = text,
            fallbackText = fallbackText,
        )

        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_MUSIC)
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }
        val code = engine.speak(
            spokenText,
            TextToSpeech.QUEUE_FLUSH,
            params,
            "dosca_manual_${System.currentTimeMillis()}",
        )
        result.success(
            mapOf(
                "ok" to (code == TextToSpeech.SUCCESS),
                "usedFallback" to usedFallback,
            ),
        )
    }

    override fun onDestroy() {
        runCatching {
            inAppTts?.stop()
            inAppTts?.shutdown()
        }
        inAppTts = null
        ttsInitialized = false
        super.onDestroy()
    }

    companion object {
        private const val VOICE_CHANNEL = "com.example.dosca/voice_alarm"
    }
}
