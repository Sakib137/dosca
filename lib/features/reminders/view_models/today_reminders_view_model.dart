import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/medicine.dart';
import '../../../data/models/today_dose_item.dart';
import '../../../data/repositories/medicine_repository.dart';

final todayRemindersProvider =
    AsyncNotifierProvider<TodayRemindersViewModel, TodayScheduleSnapshot>(
      TodayRemindersViewModel.new,
    );

/// ViewModel for Screen 3 (Home: Today's Reminders), scoped to the active
/// family profile via [activeProfileIdProvider].
class TodayRemindersViewModel extends AsyncNotifier<TodayScheduleSnapshot> {
  @override
  FutureOr<TodayScheduleSnapshot> build() {
    final profileId = ref.watch(activeProfileIdProvider);
    return ref
        .watch(medicineRepositoryProvider)
        .loadTodaySchedule(profileId: profileId);
  }

  Future<void> refresh() async {
    final profileId = ref.read(activeProfileIdProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(medicineRepositoryProvider)
          .loadTodaySchedule(profileId: profileId),
    );
  }

  /// Toggles a dose as Taken or Skipped (tapping again resets to Pending),
  /// updates stock count in SQLite, fires low-stock alerts if triggered, and
  /// reloads the schedule for the active profile.
  Future<void> toggleDoseStatus(
    TodayDoseItem item,
    DoseStatus targetStatus,
  ) async {
    final repository = ref.read(medicineRepositoryProvider);
    final activeProfile = ref.read(activeProfileProvider);
    final profileId = ref.read(activeProfileIdProvider);

    await repository.toggleDoseStatus(
      medicineId: item.medicineId,
      referenceDate: item.referenceDate,
      slot: item.slot,
      targetStatus: targetStatus,
      currentStatus: item.status,
      profileName: activeProfile.name,
    );

    state = await AsyncValue.guard(
      () => repository.loadTodaySchedule(
        profileId: profileId,
        referenceDate: item.referenceDate,
      ),
    );
  }

  /// Updates an existing medicine's editable details (e.g., pill photo or stock)
  /// and refreshes Today's Reminders.
  Future<void> updateMedicine(Medicine medicine) async {
    final repository = ref.read(medicineRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    await repository.updateMedicine(medicine);
    state = await AsyncValue.guard(
      () => repository.loadTodaySchedule(profileId: profileId),
    );
  }

  /// Updates the reminder time for a single `(medicineId, slot)`, reschedules
  /// its local notification, and refreshes Today's Reminders.
  Future<void> updateDoseTime({
    required TodayDoseItem item,
    required int hour,
    required int minute,
  }) async {
    final repository = ref.read(medicineRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final activeProfile = ref.read(activeProfileProvider);
    final settings = ref.read(settingsProvider);
    await repository.updateMedicineSlotTime(
      medicineId: item.medicineId,
      slot: item.slot,
      hour: hour,
      minute: minute,
      settings: settings,
      profileName: activeProfile.name,
    );
    state = await AsyncValue.guard(
      () => repository.loadTodaySchedule(
        profileId: profileId,
        referenceDate: item.referenceDate,
      ),
    );
  }

  /// Stops a medicine's future reminders and cancels its scheduled notifications.
  Future<void> stopMedicine(int medicineId) async {
    final repository = ref.read(medicineRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    await repository.stopMedicine(medicineId);
    state = await AsyncValue.guard(
      () => repository.loadTodaySchedule(profileId: profileId),
    );
  }

  /// Generates a 1-page A4 Doctor / Emergency Medication Summary PDF in
  /// `getTemporaryDirectory()` for the currently active profile and returns its path.
  Future<String> generateActiveProfileSummaryPdf() async {
    final repository = ref.read(medicineRepositoryProvider);
    final pdfService = ref.read(pdfSummaryServiceProvider);
    final profile = ref.read(activeProfileProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final now = DateTime.now();

    final activeMedicines = await repository.getActiveMedicinesForProfile(
      profileId,
    );
    final adherence = await repository.getSevenDayAdherence(
      profileId: profileId,
      referenceDate: now,
    );

    return pdfService.generateProfileSummaryPdf(
      profile: profile,
      activeMedicines: activeMedicines,
      adherenceSummary: adherence,
      generatedAt: now,
    );
  }
}
