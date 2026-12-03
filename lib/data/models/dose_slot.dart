import '../../core/constants/reminder_defaults.dart';

/// Daily dose slot corresponding to the `Morning + Afternoon + Night` schedule.
enum DoseSlot {
  morning(
    dbValue: 'morning',
    label: 'Morning',
    banglaLabel: 'সকাল',
    defaultHour: ReminderDefaults.morningHour,
    defaultMinute: ReminderDefaults.morningMinute,
    slotIndex: 0,
  ),
  afternoon(
    dbValue: 'afternoon',
    label: 'Afternoon',
    banglaLabel: 'দুপুর',
    defaultHour: ReminderDefaults.afternoonHour,
    defaultMinute: ReminderDefaults.afternoonMinute,
    slotIndex: 1,
  ),
  night(
    dbValue: 'night',
    label: 'Night',
    banglaLabel: 'রাত',
    defaultHour: ReminderDefaults.nightHour,
    defaultMinute: ReminderDefaults.nightMinute,
    slotIndex: 2,
  );

  const DoseSlot({
    required this.dbValue,
    required this.label,
    required this.banglaLabel,
    required this.defaultHour,
    required this.defaultMinute,
    required this.slotIndex,
  });

  final String dbValue;
  final String label;
  final String banglaLabel;
  final int defaultHour;
  final int defaultMinute;
  final int slotIndex;

  String get formattedDefaultTime =>
      ReminderDefaults.formatTimeOfDay(defaultHour, defaultMinute);

  static DoseSlot fromDbValue(String value) {
    return switch (value.trim().toLowerCase()) {
      'morning' => DoseSlot.morning,
      'afternoon' => DoseSlot.afternoon,
      'night' => DoseSlot.night,
      _ => DoseSlot.morning,
    };
  }
}
