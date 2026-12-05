import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/core/database/app_database.dart';
import 'package:dosca/core/services/notification_service.dart';
import 'package:dosca/data/models/dose_log.dart';
import 'package:dosca/data/models/dose_slot.dart';
import 'package:dosca/data/models/medicine.dart';
import 'package:dosca/data/models/profile.dart';

/// In-memory [MedicineStorage] test double that round-trips every model through
/// its SQLite `toMap()` / `fromMap()` serialization to verify persistence contracts
/// without requiring native FFI binaries.
class InMemoryMedicineStorage implements MedicineStorage {
  int _nextProfileId = 2;
  int _nextMedicineId = 1;
  int _nextScheduleId = 1;
  int _nextLogId = 1;

  final List<Map<String, Object?>> _profileRows = [
    const Profile(id: 1, name: 'Self', relation: 'Self').toMap(),
  ];
  final List<Map<String, Object?>> _medicineRows = [];
  final List<Map<String, Object?>> _scheduleRows = [];
  final List<Map<String, Object?>> _logRows = [];

  @override
  Future<List<Profile>> getProfiles() async {
    return _profileRows.map(Profile.fromMap).toList();
  }

  @override
  Future<Profile> insertProfile(Profile profile) async {
    final id = _nextProfileId++;
    final saved = Profile.fromMap({...profile.toMap(), 'id': id});
    _profileRows.add(saved.toMap());
    return saved;
  }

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
  Future<List<Medicine>> getActiveMedicines({int? profileId}) async {
    return _medicineRows
        .map(Medicine.fromMap)
        .where(
          (m) => m.isActive && (profileId == null || m.profileId == profileId),
        )
        .toList();
  }

  @override
  Future<Medicine?> getMedicineById(int medicineId) async {
    for (final row in _medicineRows) {
      if (row['id'] == medicineId) {
        return Medicine.fromMap(row);
      }
    }
    return null;
  }

  @override
  Future<void> updateMedicine(Medicine medicine) async {
    final id = medicine.id;
    if (id == null) return;
    for (var i = 0; i < _medicineRows.length; i++) {
      if (_medicineRows[i]['id'] == id) {
        _medicineRows[i] = {
          ..._medicineRows[i],
          'name': medicine.name.trim(),
          'pill_image_path': medicine.pillImagePath,
          'stock_count': medicine.stockCount < 0 ? 0 : medicine.stockCount,
          'low_stock_threshold': medicine.lowStockThreshold < 1
              ? ReminderDefaults.defaultLowStockThreshold
              : medicine.lowStockThreshold,
          'notes': medicine.notes.trim(),
        };
      }
    }
  }

  @override
  Future<Medicine?> adjustMedicineStock(int medicineId, int delta) async {
    for (var i = 0; i < _medicineRows.length; i++) {
      if (_medicineRows[i]['id'] == medicineId) {
        final current = (_medicineRows[i]['stock_count'] as int?) ?? 0;
        if (delta < 0 && current <= 0) {
          return Medicine.fromMap(_medicineRows[i]);
        }
        final next = (current + delta) < 0 ? 0 : (current + delta);
        _medicineRows[i] = {..._medicineRows[i], 'stock_count': next};
        return Medicine.fromMap(_medicineRows[i]);
      }
    }
    return null;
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
  Future<List<DoseLog>> getDoseLogsForDate(
    String doseDate, {
    int? profileId,
  }) async {
    final allowedMedIds = profileId == null
        ? null
        : _medicineRows
              .where((m) => m['profile_id'] == profileId)
              .map((m) => m['id'] as int)
              .toSet();

    return _logRows
        .map(DoseLog.fromMap)
        .where(
          (log) =>
              log.doseDate == doseDate &&
              (allowedMedIds == null || allowedMedIds.contains(log.medicineId)),
        )
        .toList();
  }

  @override
  Future<List<DoseLog>> getDoseLogsInRange({
    required String startDate,
    required String endDate,
    int? profileId,
  }) async {
    final allowedMedIds = profileId == null
        ? null
        : _medicineRows
              .where((m) => m['profile_id'] == profileId)
              .map((m) => m['id'] as int)
              .toSet();

    return _logRows
        .map(DoseLog.fromMap)
        .where(
          (log) =>
              log.doseDate.compareTo(startDate) >= 0 &&
              log.doseDate.compareTo(endDate) <= 0 &&
              (allowedMedIds == null || allowedMedIds.contains(log.medicineId)),
        )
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
  final List<(Medicine, String?)> lowStockAlerts = [];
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
  Future<void> showLowStockAlert({
    required Medicine medicine,
    String? profileName,
  }) async {
    lowStockAlerts.add((medicine, profileName));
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
