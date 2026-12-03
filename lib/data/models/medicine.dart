import '../../core/constants/reminder_defaults.dart';
import 'dose_slot.dart';
import 'extracted_medicine.dart';
import 'meal_relation.dart';

/// Persisted medicine record stored in SQLite (`medicines` table).
class Medicine {
  const Medicine({
    this.id,
    required this.name,
    required this.morning,
    required this.afternoon,
    required this.night,
    required this.mealRelation,
    required this.durationDays,
    required this.startDate,
    this.notes = '',
    this.isActive = true,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final int morning;
  final int afternoon;
  final int night;
  final MealRelation mealRelation;

  /// `0` means ongoing (`চলবে`), positive integers mean finite days.
  final int durationDays;

  /// Local start date formatted as `YYYY-MM-DD`.
  final String startDate;
  final String notes;
  final bool isActive;
  final DateTime createdAt;

  bool get isOngoing => durationDays <= 0;
  String get dosagePattern => '$morning+$afternoon+$night';

  List<DoseSlot> get activeSlots => [
    if (morning == 1) DoseSlot.morning,
    if (afternoon == 1) DoseSlot.afternoon,
    if (night == 1) DoseSlot.night,
  ];

  /// Returns whether this medicine should be taken on [date] (local calendar day).
  bool isActiveOn(DateTime date) {
    if (!isActive) return false;
    final targetDay = DateTime(date.year, date.month, date.day);
    final start = ReminderDefaults.parseDateKey(startDate);
    if (targetDay.isBefore(start)) return false;
    if (isOngoing) return true;
    final endInclusive = start.add(Duration(days: durationDays - 1));
    return !targetDay.isAfter(endInclusive);
  }

  /// Returns inclusive remaining days starting from [date], or `null` if ongoing.
  int? remainingDaysFrom(DateTime date) {
    if (isOngoing) return null;
    final targetDay = DateTime(date.year, date.month, date.day);
    final start = ReminderDefaults.parseDateKey(startDate);
    final endInclusive = start.add(Duration(days: durationDays - 1));
    final diff = endInclusive.difference(targetDay).inDays + 1;
    return diff < 0 ? 0 : diff;
  }

  /// Returns `true` if a finite duration course has ended strictly before [date].
  bool isExpiredBefore(DateTime date) {
    if (isOngoing) return false;
    final targetDay = DateTime(date.year, date.month, date.day);
    final start = ReminderDefaults.parseDateKey(startDate);
    final endInclusive = start.add(Duration(days: durationDays - 1));
    return targetDay.isAfter(endInclusive);
  }

  factory Medicine.fromDraft(
    ExtractedMedicine draft, {
    required DateTime startDate,
    DateTime? createdAt,
  }) {
    final now = createdAt ?? DateTime.now();
    return Medicine(
      name: draft.name.trim(),
      morning: draft.morning > 0 ? 1 : 0,
      afternoon: draft.afternoon > 0 ? 1 : 0,
      night: draft.night > 0 ? 1 : 0,
      mealRelation: draft.mealRelation,
      durationDays: draft.durationDays < 0 ? 0 : draft.durationDays,
      startDate: ReminderDefaults.formatDateKey(startDate),
      notes: draft.notes.trim(),
      isActive: true,
      createdAt: now,
    );
  }

  factory Medicine.fromMap(Map<String, Object?> map) {
    return Medicine(
      id: map['id'] as int?,
      name: map['name'] as String,
      morning: (map['morning'] as int? ?? 0) > 0 ? 1 : 0,
      afternoon: (map['afternoon'] as int? ?? 0) > 0 ? 1 : 0,
      night: (map['night'] as int? ?? 0) > 0 ? 1 : 0,
      mealRelation: MealRelation.fromApiValue(map['meal_relation'] as String?),
      durationDays: map['duration_days'] as int? ?? 0,
      startDate: map['start_date'] as String,
      notes: map['notes'] as String? ?? '',
      isActive: (map['is_active'] as int? ?? 1) == 1,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'morning': morning,
      'afternoon': afternoon,
      'night': night,
      'meal_relation': mealRelation.apiValue,
      'duration_days': durationDays,
      'start_date': startDate,
      'notes': notes,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
    };
  }

  Medicine copyWith({
    int? id,
    String? name,
    int? morning,
    int? afternoon,
    int? night,
    MealRelation? mealRelation,
    int? durationDays,
    String? startDate,
    String? notes,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return Medicine(
      id: id ?? this.id,
      name: name ?? this.name,
      morning: morning ?? this.morning,
      afternoon: afternoon ?? this.afternoon,
      night: night ?? this.night,
      mealRelation: mealRelation ?? this.mealRelation,
      durationDays: durationDays ?? this.durationDays,
      startDate: startDate ?? this.startDate,
      notes: notes ?? this.notes,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Persisted daily notification schedule row (`dose_schedules` table).
class DoseSchedule {
  const DoseSchedule({
    this.id,
    required this.medicineId,
    required this.slot,
    required this.hour,
    required this.minute,
    required this.notificationId,
  });

  final int? id;
  final int medicineId;
  final DoseSlot slot;
  final int hour;
  final int minute;
  final int notificationId;

  String get formattedTime => ReminderDefaults.formatTimeOfDay(hour, minute);

  factory DoseSchedule.fromMap(Map<String, Object?> map) {
    return DoseSchedule(
      id: map['id'] as int?,
      medicineId: map['medicine_id'] as int,
      slot: DoseSlot.fromDbValue(map['slot'] as String),
      hour: map['hour'] as int,
      minute: map['minute'] as int,
      notificationId: map['notification_id'] as int,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'medicine_id': medicineId,
      'slot': slot.dbValue,
      'hour': hour,
      'minute': minute,
      'notification_id': notificationId,
    };
  }
}
