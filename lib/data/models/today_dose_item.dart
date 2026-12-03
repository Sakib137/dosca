import '../../core/constants/reminder_defaults.dart';
import 'dose_log.dart';
import 'dose_slot.dart';
import 'medicine.dart';

/// Combined UI model for a single scheduled medicine dose in Today's Reminders.
class TodayDoseItem {
  const TodayDoseItem({
    required this.medicine,
    required this.slot,
    required this.scheduledHour,
    required this.scheduledMinute,
    required this.status,
    required this.referenceDate,
  });

  final Medicine medicine;
  final DoseSlot slot;
  final int scheduledHour;
  final int scheduledMinute;
  final DoseStatus status;
  final DateTime referenceDate;

  int get medicineId => medicine.id!;

  String get formattedTime =>
      ReminderDefaults.formatTimeOfDay(scheduledHour, scheduledMinute);

  String get durationLabel {
    final remaining = medicine.remainingDaysFrom(referenceDate);
    if (remaining == null) {
      return 'Ongoing (চলবে)';
    }
    return remaining == 1 ? '1 day left' : '$remaining days left';
  }

  TodayDoseItem copyWith({DoseStatus? status}) {
    return TodayDoseItem(
      medicine: medicine,
      slot: slot,
      scheduledHour: scheduledHour,
      scheduledMinute: scheduledMinute,
      status: status ?? this.status,
      referenceDate: referenceDate,
    );
  }
}
