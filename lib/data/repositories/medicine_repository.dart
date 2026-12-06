import '../../core/constants/reminder_defaults.dart';
import '../../core/database/app_database.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/pdf_summary_service.dart';
import '../../core/services/settings_service.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/extracted_medicine.dart';
import '../models/medicine.dart';
import '../models/profile.dart';
import '../models/today_dose_item.dart';

/// Snapshot of Today's Reminders grouped cleanly by Morning, Afternoon, and Night
/// for a single family profile.
class TodayScheduleSnapshot {
  const TodayScheduleSnapshot({
    required this.profileId,
    required this.referenceDate,
    required this.itemsBySlot,
    this.activeMedicines = const [],
  });

  final int profileId;
  final DateTime referenceDate;
  final Map<DoseSlot, List<TodayDoseItem>> itemsBySlot;
  final List<Medicine> activeMedicines;

  List<TodayDoseItem> itemsFor(DoseSlot slot) =>
      itemsBySlot[slot] ?? const <TodayDoseItem>[];

  List<Medicine> get lowStockMedicines =>
      activeMedicines.where((med) => med.isLowStock).toList(growable: false);

  bool get hasLowStock => lowStockMedicines.isNotEmpty;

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

  /// Tracks doses that decremented a medicine's `stock_count` from `1 -> 0`
  /// so unchecking Taken restores `0 -> 1` without accidentally starting stock
  /// tracking for medicines whose `stock_count` was originally `0` (untracked).
  final Set<(int, String, DoseSlot)> _depletedDoseKeys = {};

  /// Loads all family profiles from SQLite (seeded with default `Self`).
  Future<List<Profile>> getProfiles() => _database.getProfiles();

  /// Creates and saves a new family member profile in SQLite.
  Future<Profile> createProfile({
    required String name,
    required String relation,
  }) async {
    final trimmedName = name.trim();
    final trimmedRelation = relation.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Profile name cannot be empty.');
    }
    return _database.insertProfile(
      Profile(
        name: trimmedName,
        relation: trimmedRelation.isEmpty ? 'Family' : trimmedRelation,
      ),
    );
  }

  /// Loads today's active doses grouped by [DoseSlot] for [profileId] and
  /// cancels notifications for any finite-duration prescriptions that have ended.
  Future<TodayScheduleSnapshot> loadTodaySchedule({
    int profileId = Profile.defaultProfileId,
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

    final activeMedicines = await _database.getActiveMedicines(
      profileId: profileId,
    );
    final todayMedicines = activeMedicines
        .where((med) => med.id != null && med.isActiveOn(today))
        .toList();

    final medicineIds = todayMedicines.map((med) => med.id!).toList();
    final schedulesByMedicine = await _database.getSchedulesForMedicines(
      medicineIds,
    );
    final logs = await _database.getDoseLogsForDate(
      dateKey,
      profileId: profileId,
    );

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
      profileId: profileId,
      referenceDate: today,
      itemsBySlot: itemsBySlot,
      activeMedicines: todayMedicines,
    );
  }

  /// Persists reviewed [drafts] to SQLite under [profileId] and schedules daily
  /// local notifications using each medicine's custom slot time (or the active
  /// profile's customized default time adjusted by `beforeMealOffsetMinutes`
  /// when `mealRelation == beforeMeal`).
  Future<int> saveAndScheduleMedicines(
    List<ExtractedMedicine> drafts, {
    int profileId = Profile.defaultProfileId,
    DateTime? startDate,
    AppSettings settings = const AppSettings(),
  }) async {
    final start = startDate ?? DateTime.now();
    final validDrafts = drafts
        .where((draft) => draft.name.trim().isNotEmpty && draft.hasAtLeastOneDose)
        .toList();

    if (validDrafts.isEmpty) {
      return 0;
    }

    final profiles = await _database.getProfiles();
    final activeProfile = profiles.firstWhere(
      (p) => p.id == profileId,
      orElse: () => const Profile(
        id: Profile.defaultProfileId,
        name: 'Self',
        relation: 'Self',
      ),
    );

    final models = validDrafts
        .map(
          (draft) => Medicine.fromDraft(
            draft,
            startDate: start,
            profileId: profileId,
          ),
        )
        .toList();

    final slotTimesPerMedicine = [
      for (final draft in validDrafts)
        {
          for (final slot in DoseSlot.values)
            slot:
                draft.customSlotTimes[slot] ??
                settings.effectiveAlarmTime(
                  slot: slot,
                  mealRelation: draft.mealRelation,
                  baseOverride: activeProfile.timeForSlot(slot),
                ),
        },
    ];

    final savedEntries = await _database.insertMedicinesWithSchedules(
      models,
      slotTimesPerMedicine: slotTimesPerMedicine,
    );
    await _notificationScheduler.requestPermissions();

    for (final entry in savedEntries) {
      for (final schedule in entry.schedules) {
        await _notificationScheduler.scheduleDailyDose(
          medicine: entry.medicine,
          schedule: schedule,
          reminderMode: settings.reminderMode,
          languageCode: settings.languageCode,
          profileName: activeProfile.name,
        );
      }
    }

    return savedEntries.length;
  }

  /// Applies updated global alarm times, `beforeMealOffsetMinutes`, and
  /// `reminderMode` from [settings] across all profiles and cancels/reschedules
  /// every active local notification and automatic voice alarm.
  Future<int> rescheduleAllActiveReminders(AppSettings settings) async {
    final updatedSchedules = await _database.rescheduleAllActiveMedicines(
      settings,
    );

    await _notificationScheduler.cancelAllNotifications();
    if (updatedSchedules.isEmpty) {
      return 0;
    }

    final profiles = await _database.getProfiles();
    final profileNameById = <int, String>{
      for (final p in profiles)
        if (p.id != null) p.id!: p.name,
    };

    await _notificationScheduler.requestPermissions();
    for (final entry in updatedSchedules) {
      await _notificationScheduler.scheduleDailyDose(
        medicine: entry.medicine,
        schedule: entry.schedule,
        reminderMode: settings.reminderMode,
        languageCode: settings.languageCode,
        profileName: profileNameById[entry.medicine.profileId],
      );
    }

    return updatedSchedules.length;
  }

  /// Updates a profile's default Morning / Afternoon / Night reminder times.
  /// When [applyToExisting] is `true`, also updates all active schedules for
  /// this profile and immediately reschedules their local notifications & voice alarms.
  Future<Profile> updateProfileReminderTimes({
    required Profile profile,
    required int morningHour,
    required int morningMinute,
    required int afternoonHour,
    required int afternoonMinute,
    required int nightHour,
    required int nightMinute,
    bool applyToExisting = true,
    AppSettings settings = const AppSettings(),
  }) async {
    final updatedProfile = profile.copyWith(
      morningHour: morningHour,
      morningMinute: morningMinute,
      afternoonHour: afternoonHour,
      afternoonMinute: afternoonMinute,
      nightHour: nightHour,
      nightMinute: nightMinute,
    );

    await _database.updateProfileReminderTimes(updatedProfile);

    if (applyToExisting && updatedProfile.id != null) {
      final updatedSchedules = await _database.updateProfileActiveSlotTimes(
        profileId: updatedProfile.id!,
        timesBySlot: {
          DoseSlot.morning: (hour: morningHour, minute: morningMinute),
          DoseSlot.afternoon: (hour: afternoonHour, minute: afternoonMinute),
          DoseSlot.night: (hour: nightHour, minute: nightMinute),
        },
      );
      if (updatedSchedules.isNotEmpty) {
        await _notificationScheduler.requestPermissions();
        for (final entry in updatedSchedules) {
          await _notificationScheduler.cancelNotification(
            entry.schedule.notificationId,
          );
          await _notificationScheduler.scheduleDailyDose(
            medicine: entry.medicine,
            schedule: entry.schedule,
            reminderMode: settings.reminderMode,
            languageCode: settings.languageCode,
            profileName: updatedProfile.name,
          );
        }
      }
    }

    return updatedProfile;
  }

  /// Updates a single medicine's reminder time for [slot] and immediately
  /// reschedules its daily local notification & automatic voice alarm.
  Future<void> updateMedicineSlotTime({
    required int medicineId,
    required DoseSlot slot,
    required int hour,
    required int minute,
    AppSettings settings = const AppSettings(),
    String? profileName,
  }) async {
    final updated = await _database.updateMedicineSlotTime(
      medicineId: medicineId,
      slot: slot,
      hour: hour,
      minute: minute,
    );
    if (updated == null) return;

    await _notificationScheduler.requestPermissions();
    await _notificationScheduler.cancelNotification(
      updated.schedule.notificationId,
    );
    await _notificationScheduler.scheduleDailyDose(
      medicine: updated.medicine,
      schedule: updated.schedule,
      reminderMode: settings.reminderMode,
      languageCode: settings.languageCode,
      profileName: profileName,
    );
  }

  /// Toggles a dose between [targetStatus] (`taken` or `skipped`) and `pending`
  /// if the user taps the already-active state again.
  ///
  /// Also manages `stock_count`:
  /// - Transitioning into `taken` decrements `stock_count` by 1 if `stock_count > 0`
  ///   and fires an immediate low-stock notification if `0 < stock_count <= low_stock_threshold`.
  /// - Transitioning out of `taken` back to `pending` or `skipped` restores `stock_count` by 1
  ///   for tracked medicines.
  Future<DoseStatus> toggleDoseStatus({
    required int medicineId,
    required DateTime referenceDate,
    required DoseSlot slot,
    required DoseStatus targetStatus,
    required DoseStatus currentStatus,
    String? profileName,
  }) async {
    final nextStatus = currentStatus == targetStatus
        ? DoseStatus.pending
        : targetStatus;
    final dateKey = ReminderDefaults.formatDateKey(referenceDate);
    final doseKey = (medicineId, dateKey, slot);

    await _database.setDoseStatus(
      medicineId: medicineId,
      doseDate: dateKey,
      slot: slot,
      status: nextStatus,
    );

    final becameTaken =
        currentStatus != DoseStatus.taken && nextStatus == DoseStatus.taken;
    final leftTaken =
        currentStatus == DoseStatus.taken && nextStatus != DoseStatus.taken;

    if (becameTaken) {
      final before = await _database.getMedicineById(medicineId);
      if (before != null && before.stockCount > 0) {
        final updated = await _database.adjustMedicineStock(medicineId, -1);
        if (updated != null) {
          if (updated.stockCount == 0) {
            _depletedDoseKeys.add(doseKey);
          } else {
            _depletedDoseKeys.remove(doseKey);
          }
          if (updated.isLowStock) {
            await _notificationScheduler.showLowStockAlert(
              medicine: updated,
              profileName: profileName,
            );
          }
        }
      }
    } else if (leftTaken) {
      final before = await _database.getMedicineById(medicineId);
      final wasDepletedByThisDose = _depletedDoseKeys.remove(doseKey);
      if (before != null && (before.stockCount > 0 || wasDepletedByThisDose)) {
        await _database.adjustMedicineStock(medicineId, 1);
      }
    }

    return nextStatus;
  }

  Future<Medicine?> getMedicineById(int medicineId) =>
      _database.getMedicineById(medicineId);

  /// Updates an existing medicine's editable metadata (e.g., pill strip photo,
  /// stock count, low-stock threshold, or notes).
  Future<void> updateMedicine(Medicine medicine) =>
      _database.updateMedicine(medicine);

  /// Returns all active medicines for [profileId].
  Future<List<Medicine>> getActiveMedicinesForProfile(int profileId) =>
      _database.getActiveMedicines(profileId: profileId);

  /// Returns all low-stock active medicines for [profileId].
  Future<List<Medicine>> getLowStockMedicines(int profileId) async {
    final active = await _database.getActiveMedicines(profileId: profileId);
    return active.where((med) => med.isLowStock).toList(growable: false);
  }

  /// Computes 7-day dose adherence counts (Taken vs. Skipped) for [profileId].
  Future<AdherenceSummary> getSevenDayAdherence({
    required int profileId,
    DateTime? referenceDate,
  }) async {
    final now = referenceDate ?? DateTime.now();
    final endDate = DateTime(now.year, now.month, now.day);
    final startDate = endDate.subtract(const Duration(days: 6));

    final logs = await _database.getDoseLogsInRange(
      startDate: ReminderDefaults.formatDateKey(startDate),
      endDate: ReminderDefaults.formatDateKey(endDate),
      profileId: profileId,
    );

    var taken = 0;
    var skipped = 0;
    for (final log in logs) {
      if (log.status == DoseStatus.taken) {
        taken++;
      } else if (log.status == DoseStatus.skipped) {
        skipped++;
      }
    }

    return AdherenceSummary(
      takenCount: taken,
      skippedCount: skipped,
      startDate: startDate,
      endDate: endDate,
    );
  }

  /// Builds a clean, WhatsApp-friendly pharmacy refill message for [profile]
  /// from [lowStockMedicines].
  String buildRefillListMessage({
    required Profile profile,
    required List<Medicine> lowStockMedicines,
    DateTime? referenceDate,
  }) {
    final today = referenceDate ?? DateTime.now();
    final buffer = StringBuffer()
      ..writeln('Medicine Refill List — ${profile.name} (${profile.relation})')
      ..writeln('Date: ${ReminderDefaults.formatDisplayDate(today)}')
      ..writeln();

    for (var i = 0; i < lowStockMedicines.length; i++) {
      final med = lowStockMedicines[i];
      buffer.writeln(
        '${i + 1}. ${med.name} — ${med.stockCount} left (Dosage: ${med.dosagePattern})',
      );
    }

    buffer
      ..writeln()
      ..write('Please prepare a refill for the above medicines.');
    return buffer.toString();
  }

  /// Stops a medicine's reminders and cancels all its local notifications.
  Future<void> stopMedicine(int medicineId) async {
    final notificationIds = await _database.deactivateMedicine(medicineId);
    await _notificationScheduler.cancelNotifications(notificationIds);
  }
}
