import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/dose_slot.dart';
import '../../data/models/meal_relation.dart';
import '../constants/reminder_defaults.dart';

/// User-selectable delivery mode for reminders.
enum ReminderMode {
  messageOnly('message_only'),
  voiceOnly('voice_only'),
  both('both');

  const ReminderMode(this.storageValue);

  final String storageValue;

  bool get isVoiceEnabled => this != ReminderMode.messageOnly;
  bool get showsDetailedMessage => this != ReminderMode.voiceOnly;

  static ReminderMode fromStorageValue(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'message_only' => ReminderMode.messageOnly,
      'voice_only' => ReminderMode.voiceOnly,
      'both' => ReminderMode.both,
      _ => ReminderMode.both,
    };
  }
}

/// Immutable offline app settings persisted via `shared_preferences`.
class AppSettings {
  const AppSettings({
    this.morningHour = ReminderDefaults.morningHour,
    this.morningMinute = ReminderDefaults.morningMinute,
    this.afternoonHour = ReminderDefaults.afternoonHour,
    this.afternoonMinute = ReminderDefaults.afternoonMinute,
    this.nightHour = ReminderDefaults.nightHour,
    this.nightMinute = ReminderDefaults.nightMinute,
    this.beforeMealOffsetMinutes = 30,
    this.languageCode = 'en',
    this.reminderMode = ReminderMode.both,
  });

  static const List<int> supportedBeforeMealOffsets = [15, 30, 45];

  final int morningHour;
  final int morningMinute;
  final int afternoonHour;
  final int afternoonMinute;
  final int nightHour;
  final int nightMinute;

  /// Fires this many minutes earlier when a medicine is set to `before_meal`.
  final int beforeMealOffsetMinutes;

  /// `'en'` for English, `'bn'` for Bangla (`বাংলা`).
  final String languageCode;

  /// Controls whether reminders use Message Only, Voice Only, or Both.
  final ReminderMode reminderMode;

  bool get isBangla => languageCode == 'bn';

  ({int hour, int minute}) timeForSlot(DoseSlot slot) {
    return switch (slot) {
      DoseSlot.morning => (hour: morningHour, minute: morningMinute),
      DoseSlot.afternoon => (hour: afternoonHour, minute: afternoonMinute),
      DoseSlot.night => (hour: nightHour, minute: nightMinute),
    };
  }

  String formattedTimeForSlot(DoseSlot slot) {
    final time = timeForSlot(slot);
    return ReminderDefaults.formatTimeOfDay(time.hour, time.minute);
  }

  /// Computes the effective alarm time for [slot] and [mealRelation].
  ///
  /// When [mealRelation] is [MealRelation.beforeMeal], subtracts
  /// [beforeMealOffsetMinutes] (wrapping cleanly across midnight).
  ({int hour, int minute}) effectiveAlarmTime({
    required DoseSlot slot,
    required MealRelation mealRelation,
    ({int hour, int minute})? baseOverride,
  }) {
    final base = baseOverride ?? timeForSlot(slot);
    if (mealRelation != MealRelation.beforeMeal ||
        beforeMealOffsetMinutes <= 0) {
      return base;
    }

    final totalMinutes =
        (base.hour * 60 + base.minute - beforeMealOffsetMinutes) % 1440;
    final normalized = totalMinutes < 0 ? totalMinutes + 1440 : totalMinutes;
    return (hour: normalized ~/ 60, minute: normalized % 60);
  }

  AppSettings copyWith({
    int? morningHour,
    int? morningMinute,
    int? afternoonHour,
    int? afternoonMinute,
    int? nightHour,
    int? nightMinute,
    int? beforeMealOffsetMinutes,
    String? languageCode,
    ReminderMode? reminderMode,
  }) {
    return AppSettings(
      morningHour: morningHour ?? this.morningHour,
      morningMinute: morningMinute ?? this.morningMinute,
      afternoonHour: afternoonHour ?? this.afternoonHour,
      afternoonMinute: afternoonMinute ?? this.afternoonMinute,
      nightHour: nightHour ?? this.nightHour,
      nightMinute: nightMinute ?? this.nightMinute,
      beforeMealOffsetMinutes:
          beforeMealOffsetMinutes ?? this.beforeMealOffsetMinutes,
      languageCode: languageCode ?? this.languageCode,
      reminderMode: reminderMode ?? this.reminderMode,
    );
  }
}

/// Persists [AppSettings] offline using `shared_preferences`.
class SettingsService {
  SettingsService({Future<SharedPreferences> Function()? prefsProvider})
    : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static const String _keyMorningHour = 'dosca_morning_hour';
  static const String _keyMorningMinute = 'dosca_morning_minute';
  static const String _keyAfternoonHour = 'dosca_afternoon_hour';
  static const String _keyAfternoonMinute = 'dosca_afternoon_minute';
  static const String _keyNightHour = 'dosca_night_hour';
  static const String _keyNightMinute = 'dosca_night_minute';
  static const String _keyBeforeMealOffset = 'dosca_before_meal_offset_minutes';
  static const String _keyLanguageCode = 'dosca_language_code';
  static const String _keyReminderMode = 'dosca_reminder_mode';

  final Future<SharedPreferences> Function() _prefsProvider;

  Future<AppSettings> load() async {
    try {
      final prefs = await _prefsProvider();
      final rawOffset = prefs.getInt(_keyBeforeMealOffset) ?? 30;
      final normalizedOffset =
          AppSettings.supportedBeforeMealOffsets.contains(rawOffset)
          ? rawOffset
          : 30;
      final rawLang = prefs.getString(_keyLanguageCode) ?? 'en';
      final normalizedLang = rawLang == 'bn' ? 'bn' : 'en';
      final reminderMode = ReminderMode.fromStorageValue(
        prefs.getString(_keyReminderMode),
      );

      return AppSettings(
        morningHour: _clampHour(
          prefs.getInt(_keyMorningHour),
          ReminderDefaults.morningHour,
        ),
        morningMinute: _clampMinute(
          prefs.getInt(_keyMorningMinute),
          ReminderDefaults.morningMinute,
        ),
        afternoonHour: _clampHour(
          prefs.getInt(_keyAfternoonHour),
          ReminderDefaults.afternoonHour,
        ),
        afternoonMinute: _clampMinute(
          prefs.getInt(_keyAfternoonMinute),
          ReminderDefaults.afternoonMinute,
        ),
        nightHour: _clampHour(
          prefs.getInt(_keyNightHour),
          ReminderDefaults.nightHour,
        ),
        nightMinute: _clampMinute(
          prefs.getInt(_keyNightMinute),
          ReminderDefaults.nightMinute,
        ),
        beforeMealOffsetMinutes: normalizedOffset,
        languageCode: normalizedLang,
        reminderMode: reminderMode,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setInt(_keyMorningHour, settings.morningHour);
      await prefs.setInt(_keyMorningMinute, settings.morningMinute);
      await prefs.setInt(_keyAfternoonHour, settings.afternoonHour);
      await prefs.setInt(_keyAfternoonMinute, settings.afternoonMinute);
      await prefs.setInt(_keyNightHour, settings.nightHour);
      await prefs.setInt(_keyNightMinute, settings.nightMinute);
      await prefs.setInt(
        _keyBeforeMealOffset,
        settings.beforeMealOffsetMinutes,
      );
      await prefs.setString(_keyLanguageCode, settings.languageCode);
      await prefs.setString(_keyReminderMode, settings.reminderMode.storageValue);
    } catch (_) {
      // Safe no-op in headless/test environments without platform channels.
    }
  }

  static int _clampHour(int? raw, int fallback) {
    if (raw == null || raw < 0 || raw > 23) return fallback;
    return raw;
  }

  static int _clampMinute(int? raw, int fallback) {
    if (raw == null || raw < 0 || raw > 59) return fallback;
    return raw;
  }
}
