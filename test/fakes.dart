import 'dart:async';

import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/core/database/app_database.dart';
import 'package:dosca/core/services/notification_service.dart';
import 'package:dosca/core/services/settings_service.dart';
import 'package:dosca/core/services/voice_reminder_service.dart';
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
  Future<void> updateProfileReminderTimes(Profile profile) async {
    final id = profile.id;
    if (id == null) return;
    for (var i = 0; i < _profileRows.length; i++) {
      if (_profileRows[i]['id'] == id) {
        _profileRows[i] = {
          ..._profileRows[i],
          'morning_hour': profile.morningHour,
          'morning_minute': profile.morningMinute,
          'afternoon_hour': profile.afternoonHour,
          'afternoon_minute': profile.afternoonMinute,
          'night_hour': profile.nightHour,
          'night_minute': profile.nightMinute,
        };
      }
    }
  }

  @override
  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(
    List<Medicine> medicines, {
    List<Map<DoseSlot, ({int hour, int minute})>>? slotTimesPerMedicine,
  }) async {
    final results = <({Medicine medicine, List<DoseSchedule> schedules})>[];
    for (var i = 0; i < medicines.length; i++) {
      final medicine = medicines[i];
      final customTimes =
          (slotTimesPerMedicine != null && i < slotTimesPerMedicine.length)
          ? slotTimesPerMedicine[i]
          : const <DoseSlot, ({int hour, int minute})>{};

      final id = _nextMedicineId++;
      final savedMed = Medicine.fromMap({...medicine.toMap(), 'id': id});
      _medicineRows.add(savedMed.toMap());

      final savedSchedules = <DoseSchedule>[];
      for (final slot in savedMed.activeSlots) {
        final slotTime = customTimes[slot];
        final schedule = DoseSchedule(
          id: _nextScheduleId++,
          medicineId: id,
          slot: slot,
          hour: slotTime?.hour ?? slot.defaultHour,
          minute: slotTime?.minute ?? slot.defaultMinute,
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
  Future<({Medicine medicine, DoseSchedule schedule})?> updateMedicineSlotTime({
    required int medicineId,
    required DoseSlot slot,
    required int hour,
    required int minute,
  }) async {
    final medicine = await getMedicineById(medicineId);
    if (medicine == null) return null;

    for (var i = 0; i < _scheduleRows.length; i++) {
      if (_scheduleRows[i]['medicine_id'] == medicineId &&
          _scheduleRows[i]['slot'] == slot.dbValue) {
        _scheduleRows[i] = {
          ..._scheduleRows[i],
          'hour': hour,
          'minute': minute,
        };
        return (
          medicine: medicine,
          schedule: DoseSchedule.fromMap(_scheduleRows[i]),
        );
      }
    }

    final created = DoseSchedule(
      id: _nextScheduleId++,
      medicineId: medicineId,
      slot: slot,
      hour: hour,
      minute: minute,
      notificationId: ReminderDefaults.notificationIdFor(medicineId, slot),
    );
    _scheduleRows.add(created.toMap());
    return (medicine: medicine, schedule: created);
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  updateProfileActiveSlotTimes({
    required int profileId,
    required Map<DoseSlot, ({int hour, int minute})> timesBySlot,
  }) async {
    final activeMeds = await getActiveMedicines(profileId: profileId);
    final medById = <int, Medicine>{
      for (final med in activeMeds)
        if (med.id != null) med.id!: med,
    };

    final updated = <({Medicine medicine, DoseSchedule schedule})>[];
    for (var i = 0; i < _scheduleRows.length; i++) {
      final medId = _scheduleRows[i]['medicine_id'] as int;
      final medicine = medById[medId];
      if (medicine == null) continue;
      final slot = DoseSlot.fromDbValue(_scheduleRows[i]['slot'] as String);
      final newTime = timesBySlot[slot];
      if (newTime == null) continue;

      _scheduleRows[i] = {
        ..._scheduleRows[i],
        'hour': newTime.hour,
        'minute': newTime.minute,
      };
      updated.add((
        medicine: medicine,
        schedule: DoseSchedule.fromMap(_scheduleRows[i]),
      ));
    }
    return updated;
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  rescheduleAllActiveMedicines(AppSettings settings) async {
    for (var i = 0; i < _profileRows.length; i++) {
      _profileRows[i] = {
        ..._profileRows[i],
        'morning_hour': settings.morningHour,
        'morning_minute': settings.morningMinute,
        'afternoon_hour': settings.afternoonHour,
        'afternoon_minute': settings.afternoonMinute,
        'night_hour': settings.nightHour,
        'night_minute': settings.nightMinute,
      };
    }

    final activeMeds = await getActiveMedicines();
    final results = <({Medicine medicine, DoseSchedule schedule})>[];

    for (final med in activeMeds) {
      final medId = med.id;
      if (medId == null) continue;
      for (final slot in med.activeSlots) {
        final alarmTime = settings.effectiveAlarmTime(
          slot: slot,
          mealRelation: med.mealRelation,
        );
        final updated = await updateMedicineSlotTime(
          medicineId: medId,
          slot: slot,
          hour: alarmTime.hour,
          minute: alarmTime.minute,
        );
        if (updated != null) {
          results.add(updated);
        }
      }
    }

    return results;
  }

  @override
  Future<
    ({
      List<Map<String, Object?>> profiles,
      List<Map<String, Object?>> medicines,
      List<Map<String, Object?>> doseLogs,
    })
  >
  exportBackupTables() async {
    return (
      profiles: _profileRows
          .map((row) => Map<String, Object?>.from(row))
          .toList(),
      medicines: _medicineRows
          .map((row) => Map<String, Object?>.from(row))
          .toList(),
      doseLogs: _logRows.map((row) => Map<String, Object?>.from(row)).toList(),
    );
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  restoreBackupTables({
    required List<Map<String, Object?>> profiles,
    required List<Map<String, Object?>> medicines,
    required List<Map<String, Object?>> doseLogs,
    required AppSettings settings,
  }) async {
    _logRows.clear();
    _scheduleRows.clear();
    _medicineRows.clear();
    _profileRows.clear();

    final insertedProfileIds = <int>{};
    if (profiles.isEmpty) {
      const def = Profile(id: 1, name: 'Self', relation: 'Self');
      _profileRows.add(def.toMap());
      insertedProfileIds.add(1);
    } else {
      for (final raw in profiles) {
        final parsed = Profile.fromMap(raw);
        final id = parsed.id ?? _nextProfileId++;
        final saved = parsed.copyWith(id: id);
        _profileRows.add(saved.toMap());
        insertedProfileIds.add(id);
        if (id >= _nextProfileId) _nextProfileId = id + 1;
      }
    }

    final fallbackProfileId = insertedProfileIds.contains(1)
        ? 1
        : insertedProfileIds.first;
    final insertedMedicineIds = <int>{};
    final activeSchedules = <({Medicine medicine, DoseSchedule schedule})>[];

    for (final raw in medicines) {
      final parsed = Medicine.fromMap(raw);
      final id = parsed.id ?? _nextMedicineId++;
      final safeProfileId = insertedProfileIds.contains(parsed.profileId)
          ? parsed.profileId
          : fallbackProfileId;
      final savedMed = parsed.copyWith(id: id, profileId: safeProfileId);
      _medicineRows.add(savedMed.toMap());
      insertedMedicineIds.add(id);
      if (id >= _nextMedicineId) _nextMedicineId = id + 1;

      if (savedMed.isActive) {
        for (final slot in savedMed.activeSlots) {
          final alarmTime = settings.effectiveAlarmTime(
            slot: slot,
            mealRelation: savedMed.mealRelation,
          );
          final schedule = DoseSchedule(
            id: _nextScheduleId++,
            medicineId: id,
            slot: slot,
            hour: alarmTime.hour,
            minute: alarmTime.minute,
            notificationId: ReminderDefaults.notificationIdFor(id, slot),
          );
          _scheduleRows.add(schedule.toMap());
          activeSchedules.add((medicine: savedMed, schedule: schedule));
        }
      }
    }

    for (final raw in doseLogs) {
      final medId = raw['medicine_id'];
      if (medId is! int || !insertedMedicineIds.contains(medId)) continue;
      final parsed = DoseLog.fromMap(raw);
      if (parsed.status == DoseStatus.pending) continue;
      final id = parsed.id ?? _nextLogId++;
      _logRows.add({...parsed.toMap(), 'id': id});
      if (id >= _nextLogId) _nextLogId = id + 1;
    }

    return activeSchedules;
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
          'bangla_name': medicine.banglaName.trim(),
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
  final StreamController<String> _tapController =
      StreamController<String>.broadcast();
  final List<(Medicine, DoseSchedule)> scheduled = [];
  final List<(ReminderMode, String)> scheduledModes = [];
  final List<(Medicine, String?)> lowStockAlerts = [];
  final List<int> cancelledIds = [];
  int permissionRequests = 0;
  int cancelAllCalls = 0;
  String? initialLaunchPayload;

  @override
  Stream<String> get onNotificationTap => _tapController.stream;

  @override
  String? consumeInitialLaunchPayload() {
    final payload = initialLaunchPayload;
    initialLaunchPayload = null;
    return payload;
  }

  /// Simulates the user tapping a reminder notification with [payload].
  void emitNotificationTap(String payload) {
    _tapController.add(payload);
  }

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
    ReminderMode reminderMode = ReminderMode.both,
    String languageCode = 'en',
    String? profileName,
  }) async {
    scheduled.add((medicine, schedule));
    scheduledModes.add((reminderMode, languageCode));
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

  @override
  Future<void> cancelAllNotifications() async {
    cancelAllCalls++;
  }
}

class FakeVoiceSpeaker implements VoiceSpeaker {
  final List<(String text, String languageCode)> spokenUtterances = [];
  int stopCalls = 0;

  @override
  Future<SpeakResult> speak(
    String text, {
    required String languageCode,
    String? fallbackText,
  }) async {
    spokenUtterances.add((text, languageCode));
    return const SpeakResult(ok: true);
  }

  @override
  Future<SpeakResult> speakMedicineDose({
    required Medicine medicine,
    required DoseSlot slot,
    required String languageCode,
    String? profileName,
  }) async {
    final text = VoiceReminderService.buildSpokenDoseText(
      medicine: medicine,
      slot: slot,
      languageCode: languageCode,
      profileName: profileName,
    );
    spokenUtterances.add((text, languageCode));
    return const SpeakResult(ok: true);
  }

  @override
  Future<void> openSystemTtsSettings() async {}

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {}
}
