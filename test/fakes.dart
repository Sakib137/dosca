import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/core/database/app_database.dart';
import 'package:dosca/core/services/notification_service.dart';
import 'package:dosca/data/models/dose_log.dart';
import 'package:dosca/data/models/dose_slot.dart';
import 'package:dosca/data/models/medicine.dart';

/// In-memory [MedicineStorage] test double that round-trips every model through
/// its SQLite `toMap()` / `fromMap()` serialization to verify persistence contracts
/// without requiring native FFI binaries.
class InMemoryMedicineStorage implements MedicineStorage {
  int _nextMedicineId = 1;
  int _nextScheduleId = 1;
  int _nextLogId = 1;

  final List<Map<String, Object?>> _medicineRows = [];
  final List<Map<String, Object?>> _scheduleRows = [];
  final List<Map<String, Object?>> _logRows = [];

  @override
  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(List<Medicine> medicines) async {
    final results = <({Medicine medicine, List<DoseSchedule> schedules})>[];
    for (final medicine in medicines) {
      final id = _nextMedicineId++;
      final savedMed = Medicine.fromMap({...medicine.toMap(), 'id': id});
      _medicineRows.add(savedMed.toMap());

      final savedSchedules = <DoseSchedule>[];
      for (final slot in savedMed.activeSlots) {
        final schedule = DoseSchedule(
          id: _nextScheduleId++,
          medicineId: id,
          slot: slot,
          hour: slot.defaultHour,
          minute: slot.defaultMinute,
          notificationId: ReminderDefaults.notificationIdFor(id, slot),
        );
        final roundTripped = DoseSchedule.fromMap(schedule.toMap());
        _scheduleRows.add(roundTripped.toMap());
        savedSchedules.add(roundTripped);
      }
      results.add((medicine: savedMed, schedules: savedSchedules));
    }
    return results;
  }

  @override
  Future<List<Medicine>> getActiveMedicines() async {
    return _medicineRows
        .map(Medicine.fromMap)
        .where((m) => m.isActive)
        .toList();
  }

  @override
  Future<Map<int, List<DoseSchedule>>> getSchedulesForMedicines(
    List<int> medicineIds,
  ) async {
    final idSet = medicineIds.toSet();
    final grouped = <int, List<DoseSchedule>>{};
    for (final row in _scheduleRows) {
      final schedule = DoseSchedule.fromMap(row);
      if (idSet.contains(schedule.medicineId)) {
        grouped.putIfAbsent(schedule.medicineId, () => []).add(schedule);
      }
    }
    return grouped;
  }

  @override
  Future<List<DoseLog>> getDoseLogsForDate(String doseDate) async {
    return _logRows
        .map(DoseLog.fromMap)
        .where((log) => log.doseDate == doseDate)
        .toList();
  }

  @override
  Future<void> setDoseStatus({
    required int medicineId,
    required String doseDate,
    required DoseSlot slot,
    required DoseStatus status,
    DateTime? loggedAt,
  }) async {
    _logRows.removeWhere(
      (row) =>
          row['medicine_id'] == medicineId &&
          row['dose_date'] == doseDate &&
          row['slot'] == slot.dbValue,
    );

    if (status == DoseStatus.pending) return;

    final log = DoseLog(
      id: _nextLogId++,
      medicineId: medicineId,
      doseDate: doseDate,
      slot: slot,
      status: status,
      loggedAt: loggedAt ?? DateTime.now(),
    );
    _logRows.add(log.toMap());
  }

  @override
  Future<List<int>> deactivateMedicine(int medicineId) async {
    for (var i = 0; i < _medicineRows.length; i++) {
      if (_medicineRows[i]['id'] == medicineId) {
        _medicineRows[i] = {..._medicineRows[i], 'is_active': 0};
      }
    }
    return _scheduleRows
        .where((row) => row['medicine_id'] == medicineId)
        .map((row) => row['notification_id'] as int)
        .toList();
  }

  @override
  Future<List<int>> deactivateExpiredMedicines(DateTime referenceDate) async {
    final active = await getActiveMedicines();
    final cancelled = <int>[];
    for (final medicine in active) {
      if (medicine.id != null && medicine.isExpiredBefore(referenceDate)) {
        cancelled.addAll(await deactivateMedicine(medicine.id!));
      }
    }
    return cancelled;
  }

  @override
  Future<void> close() async {}
}

class FakeNotificationScheduler implements NotificationScheduler {
  final List<(Medicine, DoseSchedule)> scheduled = [];
  final List<int> cancelledIds = [];
  int permissionRequests = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> scheduleDailyDose({
    required Medicine medicine,
    required DoseSchedule schedule,
  }) async {
    scheduled.add((medicine, schedule));
  }

  @override
  Future<void> cancelNotification(int notificationId) async {
    cancelledIds.add(notificationId);
  }

  @override
  Future<void> cancelNotifications(Iterable<int> notificationIds) async {
    cancelledIds.addAll(notificationIds);
  }
}
