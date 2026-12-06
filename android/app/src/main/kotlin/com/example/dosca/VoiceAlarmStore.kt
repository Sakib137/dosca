package com.example.dosca

import android.content.Context
import org.json.JSONObject

data class VoiceAlarmSpec(
    val id: Int,
    val hour: Int,
    val minute: Int,
    val text: String,
    val fallbackText: String,
    val languageCode: String,
    val title: String,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("hour", hour)
        put("minute", minute)
        put("text", text)
        put("fallbackText", fallbackText)
        put("languageCode", languageCode)
        put("title", title)
    }

    companion object {
        fun fromJson(json: JSONObject): VoiceAlarmSpec? {
            val id = json.optInt("id", -1)
            val hour = json.optInt("hour", -1)
            val minute = json.optInt("minute", -1)
            val text = json.optString("text", "")
            val fallbackText = json.optString("fallbackText", text)
            val languageCode = json.optString("languageCode", "en")
            val title = json.optString("title", "Medicine Reminder")
            if (id < 0 || hour !in 0..23 || minute !in 0..59 || text.isBlank()) {
                return null
            }
            return VoiceAlarmSpec(
                id = id,
                hour = hour,
                minute = minute,
                text = text,
                fallbackText = fallbackText.ifBlank { text },
                languageCode = languageCode,
                title = title,
            )
        }
    }
}

object VoiceAlarmStore {
    private const val PREFS_NAME = "dosca_voice_alarms_v1"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun save(context: Context, spec: VoiceAlarmSpec) {
        prefs(context).edit()
            .putString(spec.id.toString(), spec.toJson().toString())
            .apply()
    }

    fun get(context: Context, id: Int): VoiceAlarmSpec? {
        val raw = prefs(context).getString(id.toString(), null) ?: return null
        return runCatching { VoiceAlarmSpec.fromJson(JSONObject(raw)) }.getOrNull()
    }

    fun getAll(context: Context): List<VoiceAlarmSpec> {
        val allEntries = prefs(context).all
        val list = mutableListOf<VoiceAlarmSpec>()
        for ((_, value) in allEntries) {
            if (value is String) {
                val parsed = runCatching { VoiceAlarmSpec.fromJson(JSONObject(value)) }.getOrNull()
                if (parsed != null) {
                    list.add(parsed)
                }
            }
        }
        return list
    }

    fun remove(context: Context, id: Int) {
        prefs(context).edit().remove(id.toString()).apply()
    }

    fun clearAll(context: Context) {
        prefs(context).edit().clear().apply()
    }
}
