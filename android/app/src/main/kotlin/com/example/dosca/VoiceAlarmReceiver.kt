package com.example.dosca

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

class VoiceAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return

        if (
            action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"
        ) {
            VoiceAlarmScheduler.rescheduleAllFromStore(context)
            return
        }

        if (action != VoiceAlarmScheduler.ACTION_SPEAK_ALARM) return

        val alarmId = intent.getIntExtra(VoiceAlarmScheduler.EXTRA_ALARM_ID, -1)
        val storedSpec = if (alarmId >= 0) VoiceAlarmStore.get(context, alarmId) else null

        val text = storedSpec?.text
            ?: intent.getStringExtra(VoiceAlarmScheduler.EXTRA_TEXT)
            ?: return
        val fallbackText = storedSpec?.fallbackText
            ?: intent.getStringExtra(VoiceAlarmScheduler.EXTRA_FALLBACK_TEXT)
            ?: text
        val languageCode = storedSpec?.languageCode
            ?: intent.getStringExtra(VoiceAlarmScheduler.EXTRA_LANGUAGE_CODE)
            ?: "en"
        val title = storedSpec?.title
            ?: intent.getStringExtra(VoiceAlarmScheduler.EXTRA_TITLE)
            ?: "Medicine Reminder"

        // Reschedule for tomorrow immediately so the daily voice alarm repeats reliably.
        if (storedSpec != null) {
            VoiceAlarmScheduler.rescheduleForNextDay(context, storedSpec)
        }

        val serviceIntent = Intent(context.applicationContext, VoiceAlarmService::class.java).apply {
            putExtra(VoiceAlarmScheduler.EXTRA_ALARM_ID, alarmId)
            putExtra(VoiceAlarmScheduler.EXTRA_TEXT, text)
            putExtra(VoiceAlarmScheduler.EXTRA_FALLBACK_TEXT, fallbackText)
            putExtra(VoiceAlarmScheduler.EXTRA_LANGUAGE_CODE, languageCode)
            putExtra(VoiceAlarmScheduler.EXTRA_TITLE, title)
        }

        try {
            ContextCompat.startForegroundService(context.applicationContext, serviceIntent)
        } catch (_: Exception) {
            // Avoid crashing the BroadcastReceiver if OS restricts FGS start.
        }
    }
}
