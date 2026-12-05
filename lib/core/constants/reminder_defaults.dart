import '../../data/models/dose_slot.dart';

/// App-wide scheduling defaults and local-date formatting helpers.
abstract final class ReminderDefaults {
  static const int morningHour = 8;
  static const int morningMinute = 30;

  static const int afternoonHour = 14;
  static const int afternoonMinute = 0;

  static const int nightHour = 21;
  static const int nightMinute = 30;

  static const String defaultTimezone = 'Asia/Dhaka';
  static const int defaultLowStockThreshold = 3;

  /// Generates a deterministic, collision-free 32-bit notification ID
  /// for a `(medicineId, slot)` pair.
  static int notificationIdFor(int medicineId, DoseSlot slot) {
    return medicineId * 10 + slot.slotIndex;
  }

  /// Generates a deterministic notification ID for low-stock refill alerts
  /// without colliding with daily dose reminder IDs.
  static int lowStockNotificationIdFor(int medicineId) {
    return 1000000 + medicineId;
  }

  /// Formats a [DateTime] into a timezone-independent local date key `YYYY-MM-DD`.
  static String formatDateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  /// Parses a `YYYY-MM-DD` date key into a local midnight [DateTime].
  static DateTime parseDateKey(String dateKey) {
    final parts = dateKey.split('-');
    if (parts.length != 3) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day);
    }
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts[1]) ?? DateTime.now().month;
    final day = int.tryParse(parts[2]) ?? DateTime.now().day;
    return DateTime(year, month, day);
  }

  /// Formats a 24-hour `(hour, minute)` pair as `8:30 AM` / `2:00 PM`.
  static String formatTimeOfDay(int hour, int minute) {
    final period = hour >= 12 ? 'PM' : 'AM';
    final displayHour = switch (hour % 12) {
      0 => 12,
      final h => h,
    };
    final displayMinute = minute.toString().padLeft(2, '0');
    return '$displayHour:$displayMinute $period';
  }

  /// Formats a readable day header such as `Thu, 3 Dec 2026`.
  static String formatDisplayDate(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final weekday = weekdays[date.weekday - 1];
    final month = months[date.month - 1];
    return '$weekday, ${date.day} $month ${date.year}';
  }
}
