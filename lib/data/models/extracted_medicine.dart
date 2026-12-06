import '../../core/constants/reminder_defaults.dart';
import 'dose_slot.dart';
import 'meal_relation.dart';

/// Confidence reported by Gemini when extracting a medicine line.
enum ExtractionConfidence {
  high('high'),
  low('low');

  const ExtractionConfidence(this.apiValue);

  final String apiValue;

  static ExtractionConfidence fromApiValue(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'high' => ExtractionConfidence.high,
      'low' => ExtractionConfidence.low,
      _ => ExtractionConfidence.low,
    };
  }
}

/// Editable draft medicine returned by the Gemini API before the user
/// reviews, corrects, and saves it on the Review & Confirm safety gate.
class ExtractedMedicine {
  const ExtractedMedicine({
    required this.localId,
    required this.name,
    this.banglaName = '',
    required this.morning,
    required this.afternoon,
    required this.night,
    required this.mealRelation,
    required this.durationDays,
    required this.confidence,
    this.notes = '',
    this.pillImagePath,
    this.stockCount = 0,
    this.lowStockThreshold = ReminderDefaults.defaultLowStockThreshold,
    this.customSlotTimes = const {},
  });

  final String localId;
  final String name;

  /// Phonetic Bangla spelling (e.g. "নাপা এক্সট্রা ৫০০ মিলিগ্রাম") for natural
  /// Bangla TTS voice reminders.
  final String banglaName;
  final int morning;
  final int afternoon;
  final int night;
  final MealRelation mealRelation;

  /// `0` indicates ongoing (`চলবে`); positive integers represent finite days.
  final int durationDays;
  final ExtractionConfidence confidence;
  final String notes;
  final String? pillImagePath;
  final int stockCount;
  final int lowStockThreshold;

  /// Optional per-medicine custom reminder times overriding profile defaults.
  final Map<DoseSlot, ({int hour, int minute})> customSlotTimes;

  bool get isLowConfidence => confidence == ExtractionConfidence.low;
  bool get isOngoing => durationDays <= 0;
  bool get hasAtLeastOneDose => morning == 1 || afternoon == 1 || night == 1;
  String get dosagePattern => '$morning+$afternoon+$night';

  factory ExtractedMedicine.fromJson(
    Map<String, dynamic> json, {
    required String localId,
  }) {
    final parsedName = (json['name'] as String? ?? '').trim();
    final parsedBanglaName = (json['bangla_name'] as String? ?? '').trim();
    final parsedMorning = _parseBinaryDose(json['morning']);
    final parsedAfternoon = _parseBinaryDose(json['afternoon']);
    final parsedNight = _parseBinaryDose(json['night']);
    final parsedDuration = _parseDurationDays(json['duration_days']);
    final parsedNotes = (json['notes'] as String? ?? '').trim();
    final parsedConfidence = ExtractionConfidence.fromApiValue(
      json['confidence'] as String?,
    );

    // If a medicine has no doses detected or an empty name, always flag as low confidence.
    final effectiveConfidence =
        (parsedName.isEmpty ||
            (parsedMorning == 0 && parsedAfternoon == 0 && parsedNight == 0))
        ? ExtractionConfidence.low
        : parsedConfidence;

    return ExtractedMedicine(
      localId: localId,
      name: parsedName,
      banglaName: parsedBanglaName,
      morning: parsedMorning,
      afternoon: parsedAfternoon,
      night: parsedNight,
      mealRelation: MealRelation.fromApiValue(json['meal_relation'] as String?),
      durationDays: parsedDuration,
      confidence: effectiveConfidence,
      notes: parsedNotes,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'bangla_name': banglaName,
      'morning': morning,
      'afternoon': afternoon,
      'night': night,
      'meal_relation': mealRelation.apiValue,
      'duration_days': durationDays,
      'confidence': confidence.apiValue,
      'notes': notes,
      if (pillImagePath != null) 'pill_image_path': pillImagePath,
      'stock_count': stockCount,
      'low_stock_threshold': lowStockThreshold,
    };
  }

  ExtractedMedicine copyWith({
    String? localId,
    String? name,
    String? banglaName,
    int? morning,
    int? afternoon,
    int? night,
    MealRelation? mealRelation,
    int? durationDays,
    ExtractionConfidence? confidence,
    String? notes,
    String? pillImagePath,
    bool clearPillImagePath = false,
    int? stockCount,
    int? lowStockThreshold,
    Map<DoseSlot, ({int hour, int minute})>? customSlotTimes,
  }) {
    return ExtractedMedicine(
      localId: localId ?? this.localId,
      name: name ?? this.name,
      banglaName: banglaName ?? this.banglaName,
      morning: morning ?? this.morning,
      afternoon: afternoon ?? this.afternoon,
      night: night ?? this.night,
      mealRelation: mealRelation ?? this.mealRelation,
      durationDays: durationDays ?? this.durationDays,
      confidence: confidence ?? this.confidence,
      notes: notes ?? this.notes,
      pillImagePath: clearPillImagePath
          ? null
          : (pillImagePath ?? this.pillImagePath),
      stockCount: stockCount ?? this.stockCount,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      customSlotTimes: customSlotTimes ?? this.customSlotTimes,
    );
  }

  static int _parseBinaryDose(Object? raw) {
    return switch (raw) {
      final int value => value > 0 ? 1 : 0,
      final double value => value > 0 ? 1 : 0,
      final bool value => value ? 1 : 0,
      final String value => (double.tryParse(value.trim()) ?? 0) > 0 ? 1 : 0,
      _ => 0,
    };
  }

  static int _parseDurationDays(Object? raw) {
    final parsed = switch (raw) {
      final int value => value,
      final double value => value.round(),
      final String value => int.tryParse(value.trim()) ?? 0,
      _ => 0,
    };
    return parsed < 0 ? 0 : parsed;
  }
}
