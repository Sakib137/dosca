import '../../core/constants/reminder_defaults.dart';
import 'dose_slot.dart';

/// Persisted family member profile stored in SQLite (`profiles` table),
/// including customizable default reminder times for Morning, Afternoon, and Night.
class Profile {
  const Profile({
    this.id,
    required this.name,
    this.relation = 'Self',
    this.morningHour = ReminderDefaults.morningHour,
    this.morningMinute = ReminderDefaults.morningMinute,
    this.afternoonHour = ReminderDefaults.afternoonHour,
    this.afternoonMinute = ReminderDefaults.afternoonMinute,
    this.nightHour = ReminderDefaults.nightHour,
    this.nightMinute = ReminderDefaults.nightMinute,
  });

  static const int defaultProfileId = 1;

  final int? id;
  final String name;
  final String relation;
  final int morningHour;
  final int morningMinute;
  final int afternoonHour;
  final int afternoonMinute;
  final int nightHour;
  final int nightMinute;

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

  factory Profile.fromMap(Map<String, Object?> map) {
    final rawName = (map['name'] as String? ?? 'Self').trim();
    final rawRelation = (map['relation'] as String? ?? 'Self').trim();
    return Profile(
      id: map['id'] as int?,
      name: rawName.isEmpty ? 'Self' : rawName,
      relation: rawRelation.isEmpty ? 'Self' : rawRelation,
      morningHour: _clampHour(
        map['morning_hour'] as int?,
        ReminderDefaults.morningHour,
      ),
      morningMinute: _clampMinute(
        map['morning_minute'] as int?,
        ReminderDefaults.morningMinute,
      ),
      afternoonHour: _clampHour(
        map['afternoon_hour'] as int?,
        ReminderDefaults.afternoonHour,
      ),
      afternoonMinute: _clampMinute(
        map['afternoon_minute'] as int?,
        ReminderDefaults.afternoonMinute,
      ),
      nightHour: _clampHour(
        map['night_hour'] as int?,
        ReminderDefaults.nightHour,
      ),
      nightMinute: _clampMinute(
        map['night_minute'] as int?,
        ReminderDefaults.nightMinute,
      ),
    );
  }

  Map<String, Object?> toMap() {
    final trimmedName = name.trim();
    final trimmedRelation = relation.trim();
    return {
      if (id != null) 'id': id,
      'name': trimmedName.isEmpty ? 'Self' : trimmedName,
      'relation': trimmedRelation.isEmpty ? 'Self' : trimmedRelation,
      'morning_hour': morningHour,
      'morning_minute': morningMinute,
      'afternoon_hour': afternoonHour,
      'afternoon_minute': afternoonMinute,
      'night_hour': nightHour,
      'night_minute': nightMinute,
    };
  }

  Profile copyWith({
    int? id,
    String? name,
    String? relation,
    int? morningHour,
    int? morningMinute,
    int? afternoonHour,
    int? afternoonMinute,
    int? nightHour,
    int? nightMinute,
  }) {
    return Profile(
      id: id ?? this.id,
      name: name ?? this.name,
      relation: relation ?? this.relation,
      morningHour: morningHour ?? this.morningHour,
      morningMinute: morningMinute ?? this.morningMinute,
      afternoonHour: afternoonHour ?? this.afternoonHour,
      afternoonMinute: afternoonMinute ?? this.afternoonMinute,
      nightHour: nightHour ?? this.nightHour,
      nightMinute: nightMinute ?? this.nightMinute,
    );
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
