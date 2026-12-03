import '../../core/constants/reminder_defaults.dart';
import '../../core/database/app_database.dart';
import '../../core/services/notification_service.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/extracted_medicine.dart';
import '../models/medicine.dart';
import '../models/today_dose_item.dart';

/// Snapshot of Today's Reminders grouped cleanly by Morning, Afternoon, and Night.
class TodayScheduleSnapshot {
  const TodayScheduleSnapshot({
    required this.referenceDate,
    required this.itemsBySlot,
  });

  final DateTime referenceDate;
  final Map<DoseSlot, List<TodayDoseItem>> itemsBySlot;

  List<TodayDoseItem> itemsFor(DoseSlot slot) =>
      itemsBySlot[slot] ?? const <TodayDoseItem>[];

  int get totalDoses =>
      itemsBySlot.values.fold<int>(0, (sum, list) => sum + list.length);

  int get takenDoses => itemsBySlot.values.fold<int>(
    0,
    (sum, list) =>
        sum + list.where((item) => item.status == DoseStatus.taken).length,
  );

  int get skippedDoses => itemsBySlot.values.fold<int>(
    0,
    (sum, list) =>
        sum + list.where((item) => item.status == DoseStatus.skipped).length,
  );

  bool get isEmpty => totalDoses == 0;
}

/// Single source of truth coordinating offline SQLite storage ([MedicineStorage])
/// and local reminder scheduling ([NotificationScheduler]).
class MedicineRepository {
  MedicineRepository({
    required this._database,
    required this._notificationScheduler,
  });

  final MedicineStorage _database;
  final NotificationScheduler _notificationScheduler;

  /// Loads today's active doses grouped by [DoseSlot] and cancels notifications
  /// for any finite-duration prescriptions that have already ended.
  Future<TodayScheduleSnapshot> loadTodaySchedule({
    DateTime? referenceDate,
  }) async {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateKey = ReminderDefaults.formatDateKey(today);

    // Clean up expired finite-duration medicines so old notifications stop firing.
    final expiredNotificationIds = await _database.deactivateExpiredMedicines(
      today,
    );
    if (expiredNotificationIds.isNotEmpty) {
      await _notificationScheduler.cancelNotifications(expiredNotificationIds);
    }

    final activeMedicines = await _database.getActiveMedicines();
    final todayMedicines = activeMedicines
        .where((med) => med.id != null && med.isActiveOn(today))
        .toList();

    final medicineIds = todayMedicines.map((med) => med.id!).toList();
    final schedulesByMedicine = await _database.getSchedulesForMedicines(
      medicineIds,
    );
    final logs = await _database.getDoseLogsForDate(dateKey);

    final statusByKey = <(int, DoseSlot), DoseStatus>{
      for (final log in logs) (log.medicineId, log.slot): log.status,
    };

    final itemsBySlot = <DoseSlot, List<TodayDoseItem>>{
      DoseSlot.morning: [],
      DoseSlot.afternoon: [],
      DoseSlot.night: [],
    };

    for (final medicine in todayMedicines) {
      final medicineSchedules =
          schedulesByMedicine[medicine.id!] ?? const <DoseSchedule>[];
      final scheduleBySlot = <DoseSlot, DoseSchedule>{
        for (final s in medicineSchedules) s.slot: s,
      };

      for (final slot in medicine.activeSlots) {
        final schedule = scheduleBySlot[slot];
        final status = statusByKey[(medicine.id!, slot)] ?? DoseStatus.pending;

        itemsBySlot[slot]!.add(
          TodayDoseItem(
            medicine: medicine,
            slot: slot,
            scheduledHour: schedule?.hour ?? slot.defaultHour,
            scheduledMinute: schedule?.minute ?? slot.defaultMinute,
            status: status,
            referenceDate: today,
          ),
        );
      }
    }

    return TodayScheduleSnapshot(
      referenceDate: today,
      itemsBySlot: itemsBySlot,
    );
  }

  /// Persists reviewed [drafts] to SQLite and schedules daily local notifications
  /// at Morning (8:30 AM), Afternoon (2:00 PM), and Night (9:30 PM).
  Future<int> saveAndScheduleMedicines(
    List<ExtractedMedicine> drafts, {
    DateTime? startDate,
  }) async {
    final start = startDate ?? DateTime.now();
    final models = drafts
        .where((draft) => draft.name.trim().isNotEmpty && draft.hasAtLeastOneDose)
        .map((draft) => Medicine.fromDraft(draft, startDate: start))
        .toList();

    if (models.isEmpty) {
      return 0;
    }

    final savedEntries = await _database.insertMedicinesWithSchedules(models);
    await _notificationScheduler.requestPermissions();

    for (final entry in savedEntries) {
      for (final schedule in entry.schedules) {
        await _notificationScheduler.scheduleDailyDose(
          medicine: entry.medicine,
          schedule: schedule,
        );
      }
    }

    return savedEntries.length;
  }

  /// Toggles a dose between [targetStatus] (`taken` or `skipped`) and `pending`
  /// if the user taps the already-active state again.
  Future<DoseStatus> toggleDoseStatus({
    required int medicineId,
    required DateTime referenceDate,
    required DoseSlot slot,
    required DoseStatus targetStatus,
    required DoseStatus currentStatus,
  }) async {
    final nextStatus = currentStatus == targetStatus
        ? DoseStatus.pending
        : targetStatus;
    final dateKey = ReminderDefaults.formatDateKey(referenceDate);

    await _database.setDoseStatus(
      medicineId: medicineId,
      doseDate: dateKey,
      slot: slot,
      status: nextStatus,
    );

    return nextStatus;
  }

  /// Stops a medicine's reminders and cancels all its local notifications.
  Future<void> stopMedicine(int medicineId) async {
    final notificationIds = await _database.deactivateMedicine(medicineId);
    await _notificationScheduler.cancelNotifications(notificationIds);
  }
}
