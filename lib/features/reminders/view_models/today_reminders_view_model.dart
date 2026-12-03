import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/today_dose_item.dart';
import '../../../data/repositories/medicine_repository.dart';

final todayRemindersProvider =
    AsyncNotifierProvider<TodayRemindersViewModel, TodayScheduleSnapshot>(
      TodayRemindersViewModel.new,
    );

/// ViewModel for Screen 3 (Home: Today's Reminders).
class TodayRemindersViewModel extends AsyncNotifier<TodayScheduleSnapshot> {
  @override
  FutureOr<TodayScheduleSnapshot> build() {
    return ref.watch(medicineRepositoryProvider).loadTodaySchedule();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(medicineRepositoryProvider).loadTodaySchedule(),
    );
  }

  /// Toggles a dose as Taken or Skipped (tapping again resets to Pending)
  /// and persists the change immediately to SQLite.
  Future<void> toggleDoseStatus(
    TodayDoseItem item,
    DoseStatus targetStatus,
  ) async {
    final repository = ref.read(medicineRepositoryProvider);
    await repository.toggleDoseStatus(
      medicineId: item.medicineId,
      referenceDate: item.referenceDate,
      slot: item.slot,
      targetStatus: targetStatus,
      currentStatus: item.status,
    );
    state = await AsyncValue.guard(
      () => repository.loadTodaySchedule(referenceDate: item.referenceDate),
    );
  }

  /// Stops a medicine's future reminders and cancels its scheduled notifications.
  Future<void> stopMedicine(int medicineId) async {
    final repository = ref.read(medicineRepositoryProvider);
    await repository.stopMedicine(medicineId);
    state = await AsyncValue.guard(repository.loadTodaySchedule);
  }
}
