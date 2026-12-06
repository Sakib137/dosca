package com.example.dosca

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

object VoiceAlarmScheduler {
    const val ACTION_SPEAK_ALARM = "com.example.dosca.ACTION_SPEAK_VOICE_ALARM"
    const val EXTRA_ALARM_ID = "alarm_id"
    const val EXTRA_TEXT = "text"
    const val EXTRA_FALLBACK_TEXT = "fallback_text"
    const val EXTRA_LANGUAGE_CODE = "language_code"
    const val EXTRA_TITLE = "title"

    private const val REQUEST_CODE_OFFSET = 200000

    fun scheduleDaily(context: Context, spec: VoiceAlarmSpec) {
        VoiceAlarmStore.save(context, spec)
        val triggerAtMillis = computeNextTriggerMillis(spec.hour, spec.minute, forceNextDay = false)
        scheduleExactOrFallback(context, spec, triggerAtMillis)
    }

    fun rescheduleForNextDay(context: Context, spec: VoiceAlarmSpec) {
        VoiceAlarmStore.save(context, spec)
        val triggerAtMillis = computeNextTriggerMillis(spec.hour, spec.minute, forceNextDay = true)
        scheduleExactOrFallback(context, spec, triggerAtMillis)
    }

    fun cancel(context: Context, id: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val pendingIntent = buildPendingIntent(
            context = context,
            spec = VoiceAlarmSpec(
                id = id,
                hour = 0,
                minute = 0,
                text = "",
                fallbackText = "",
                languageCode = "en",
                title = "",
            ),
            flags = PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pendingIntent != null) {
            alarmManager?.cancel(pendingIntent)
            pendingIntent.cancel()
        }
        VoiceAlarmStore.remove(context, id)
    }

    fun cancelAll(context: Context) {
        val existing = VoiceAlarmStore.getAll(context)
        for (spec in existing) {
            cancel(context, spec.id)
        }
        VoiceAlarmStore.clearAll(context)
    }

    fun rescheduleAllFromStore(context: Context) {
        val all = VoiceAlarmStore.getAll(context)
        for (spec in all) {
            val triggerAtMillis = computeNextTriggerMillis(spec.hour, spec.minute, forceNextDay = false)
            scheduleExactOrFallback(context, spec, triggerAtMillis)
        }
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return false
        return alarmManager.canScheduleExactAlarms()
    }

    private fun scheduleExactOrFallback(
        context: Context,
        spec: VoiceAlarmSpec,
        triggerAtMillis: Long,
    ) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val pendingIntent = buildPendingIntent(
            context = context,
            spec = spec,
            flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        ) ?: return

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                }
            } else {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        }
    }

    private fun buildPendingIntent(
        context: Context,
        spec: VoiceAlarmSpec,
        flags: Int,
    ): PendingIntent? {
        val intent = Intent(context.applicationContext, VoiceAlarmReceiver::class.java).apply {
            action = ACTION_SPEAK_ALARM
            putExtra(EXTRA_ALARM_ID, spec.id)
            putExtra(EXTRA_TEXT, spec.text)
            putExtra(EXTRA_FALLBACK_TEXT, spec.fallbackText)
            putExtra(EXTRA_LANGUAGE_CODE, spec.languageCode)
            putExtra(EXTRA_TITLE, spec.title)
        }
        return PendingIntent.getBroadcast(
            context.applicationContext,
            REQUEST_CODE_OFFSET + spec.id,
            intent,
            flags,
        )
    }

    private fun computeNextTriggerMillis(
        hour: Int,
        minute: Int,
        forceNextDay: Boolean,
    ): Long {
        val now = Calendar.getInstance()
        val target = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (forceNextDay || target.timeInMillis <= now.timeInMillis) {
            target.add(Calendar.DAY_OF_YEAR, 1)
        }
        return target.timeInMillis
    }
}
