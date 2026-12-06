import '../../core/constants/reminder_defaults.dart';
import 'dose_slot.dart';
import 'extracted_medicine.dart';
import 'meal_relation.dart';
import 'profile.dart';

/// Persisted medicine record stored in SQLite (`medicines` table).
class Medicine {
  const Medicine({
    this.id,
    this.profileId = Profile.defaultProfileId,
    required this.name,
    this.banglaName = '',
    required this.morning,
    required this.afternoon,
    required this.night,
    required this.mealRelation,
    required this.durationDays,
    required this.startDate,
    this.notes = '',
    this.pillImagePath,
    this.stockCount = 0,
    this.lowStockThreshold = ReminderDefaults.defaultLowStockThreshold,
    this.isActive = true,
    required this.createdAt,
  });

  final int? id;
  final int profileId;
  final String name;

  /// Phonetic Bangla name used by offline TTS for natural Bangla pronunciation.
  final String banglaName;
  final int morning;
  final int afternoon;
  final int night;
  final MealRelation mealRelation;

  /// `0` means ongoing (`চলবে`), positive integers mean finite days.
  final int durationDays;

  /// Local start date formatted as `YYYY-MM-DD`.
  final String startDate;
  final String notes;
  final String? pillImagePath;

  /// Remaining tablets/units in stock. `0` means untracked (or depleted).
  final int stockCount;
  final int lowStockThreshold;
  final bool isActive;
  final DateTime createdAt;

  bool get isOngoing => durationDays <= 0;
  bool get isStockTracked => stockCount > 0;
  bool get isLowStock => stockCount > 0 && stockCount <= lowStockThreshold;
  String get dosagePattern => '$morning+$afternoon+$night';

  /// Returns the natural spoken name for [languageCode] (`'bn'` prefers
  /// phonetic [banglaName] when available, otherwise falls back to [name]).
  String spokenNameFor(String languageCode) {
    if (languageCode == 'bn' && banglaName.trim().isNotEmpty) {
      return banglaName.trim();
    }
    return name;
  }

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
    int profileId = Profile.defaultProfileId,
    DateTime? createdAt,
  }) {
    final now = createdAt ?? DateTime.now();
    final trimmedPillPath = draft.pillImagePath?.trim();
    return Medicine(
      profileId: profileId,
      name: draft.name.trim(),
      banglaName: draft.banglaName.trim(),
      morning: draft.morning > 0 ? 1 : 0,
      afternoon: draft.afternoon > 0 ? 1 : 0,
      night: draft.night > 0 ? 1 : 0,
      mealRelation: draft.mealRelation,
      durationDays: draft.durationDays < 0 ? 0 : draft.durationDays,
      startDate: ReminderDefaults.formatDateKey(startDate),
      notes: draft.notes.trim(),
      pillImagePath: (trimmedPillPath == null || trimmedPillPath.isEmpty)
          ? null
          : trimmedPillPath,
      stockCount: draft.stockCount < 0 ? 0 : draft.stockCount,
      lowStockThreshold: draft.lowStockThreshold < 1
          ? ReminderDefaults.defaultLowStockThreshold
          : draft.lowStockThreshold,
      isActive: true,
      createdAt: now,
    );
  }

  factory Medicine.fromMap(Map<String, Object?> map) {
    final rawPillPath = (map['pill_image_path'] as String?)?.trim();
    final rawStock = map['stock_count'] as int? ?? 0;
    final rawThreshold =
        map['low_stock_threshold'] as int? ??
        ReminderDefaults.defaultLowStockThreshold;
    return Medicine(
      id: map['id'] as int?,
      profileId: map['profile_id'] as int? ?? Profile.defaultProfileId,
      name: map['name'] as String,
      banglaName: (map['bangla_name'] as String? ?? '').trim(),
      morning: (map['morning'] as int? ?? 0) > 0 ? 1 : 0,
      afternoon: (map['afternoon'] as int? ?? 0) > 0 ? 1 : 0,
      night: (map['night'] as int? ?? 0) > 0 ? 1 : 0,
      mealRelation: MealRelation.fromApiValue(map['meal_relation'] as String?),
      durationDays: map['duration_days'] as int? ?? 0,
      startDate: map['start_date'] as String,
      notes: map['notes'] as String? ?? '',
      pillImagePath: (rawPillPath == null || rawPillPath.isEmpty)
          ? null
          : rawPillPath,
      stockCount: rawStock < 0 ? 0 : rawStock,
      lowStockThreshold: rawThreshold < 1
          ? ReminderDefaults.defaultLowStockThreshold
          : rawThreshold,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'profile_id': profileId,
      'name': name,
      'bangla_name': banglaName,
      'morning': morning,
      'afternoon': afternoon,
      'night': night,
      'meal_relation': mealRelation.apiValue,
      'duration_days': durationDays,
      'start_date': startDate,
      'notes': notes,
      'pill_image_path': pillImagePath,
      'stock_count': stockCount,
      'low_stock_threshold': lowStockThreshold,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
    };
  }

  Medicine copyWith({
    int? id,
    int? profileId,
    String? name,
    String? banglaName,
    int? morning,
    int? afternoon,
    int? night,
    MealRelation? mealRelation,
    int? durationDays,
    String? startDate,
    String? notes,
    String? pillImagePath,
    bool clearPillImagePath = false,
    int? stockCount,
    int? lowStockThreshold,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return Medicine(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      name: name ?? this.name,
      banglaName: banglaName ?? this.banglaName,
      morning: morning ?? this.morning,
      afternoon: afternoon ?? this.afternoon,
      night: night ?? this.night,
      mealRelation: mealRelation ?? this.mealRelation,
      durationDays: durationDays ?? this.durationDays,
      startDate: startDate ?? this.startDate,
      notes: notes ?? this.notes,
      pillImagePath: clearPillImagePath
          ? null
          : (pillImagePath ?? this.pillImagePath),
      stockCount: stockCount ?? this.stockCount,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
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
