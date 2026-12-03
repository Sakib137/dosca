import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/data/models/dose_log.dart';
import 'package:dosca/data/models/dose_slot.dart';
import 'package:dosca/data/models/extracted_medicine.dart';
import 'package:dosca/data/models/meal_relation.dart';
import 'package:dosca/data/repositories/medicine_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  late InMemoryMedicineStorage storage;
  late FakeNotificationScheduler scheduler;
  late MedicineRepository repository;

  setUp(() {
    storage = InMemoryMedicineStorage();
    scheduler = FakeNotificationScheduler();
    repository = MedicineRepository(
      database: storage,
      notificationScheduler: scheduler,
    );
  });

  test(
    'saves reviewed drafts, schedules default daily times, and groups Today doses',
    () async {
      final today = DateTime(2026, 12, 3);
      final savedCount = await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: '1',
            name: 'Sergel 20mg',
            morning: 1,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.beforeMeal,
            durationDays: 14,
            confidence: ExtractionConfidence.high,
            notes: '30 mins before meal',
          ),
          ExtractedMedicine(
            localId: '2',
            name: 'Napa Extra 500mg',
            morning: 1,
            afternoon: 1,
            night: 1,
            mealRelation: MealRelation.afterMeal,
            durationDays: 0, // Ongoing (চলবে)
            confidence: ExtractionConfidence.low,
            notes: 'Ongoing (চলবে)',
          ),
        ],
        startDate: today,
      );

      expect(savedCount, 2);
      expect(scheduler.permissionRequests, 1);
      // 2 slots for Sergel + 3 slots for Napa = 5 scheduled daily notifications.
      expect(scheduler.scheduled.length, 5);

      final morningSchedule = scheduler.scheduled
          .firstWhere((entry) => entry.$2.slot == DoseSlot.morning)
          .$2;
      final afternoonSchedule = scheduler.scheduled
          .firstWhere((entry) => entry.$2.slot == DoseSlot.afternoon)
          .$2;
      final nightSchedule = scheduler.scheduled
          .firstWhere((entry) => entry.$2.slot == DoseSlot.night)
          .$2;

      expect(morningSchedule.hour, ReminderDefaults.morningHour);
      expect(morningSchedule.minute, ReminderDefaults.morningMinute);
      expect(afternoonSchedule.hour, ReminderDefaults.afternoonHour);
      expect(afternoonSchedule.minute, ReminderDefaults.afternoonMinute);
      expect(nightSchedule.hour, ReminderDefaults.nightHour);
      expect(nightSchedule.minute, ReminderDefaults.nightMinute);

      final snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(snapshot.itemsFor(DoseSlot.morning).length, 2);
      expect(snapshot.itemsFor(DoseSlot.afternoon).length, 1);
      expect(snapshot.itemsFor(DoseSlot.night).length, 2);
      expect(snapshot.totalDoses, 5);
      expect(snapshot.takenDoses, 0);
    },
  );

  test(
    'persists Taken / Skipped toggles and resets to Pending on second tap',
    () async {
      final today = DateTime(2026, 12, 3);
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: '1',
            name: 'Monas 10mg',
            morning: 0,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.afterMeal,
            durationDays: 30,
            confidence: ExtractionConfidence.high,
          ),
        ],
        startDate: today,
      );

      var snapshot = await repository.loadTodaySchedule(referenceDate: today);
      final nightDose = snapshot.itemsFor(DoseSlot.night).single;
      expect(nightDose.status, DoseStatus.pending);

      // Mark as Taken
      await repository.toggleDoseStatus(
        medicineId: nightDose.medicineId,
        referenceDate: today,
        slot: DoseSlot.night,
        targetStatus: DoseStatus.taken,
        currentStatus: DoseStatus.pending,
      );
      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(snapshot.itemsFor(DoseSlot.night).single.status, DoseStatus.taken);
      expect(snapshot.takenDoses, 1);

      // Switch to Skipped
      await repository.toggleDoseStatus(
        medicineId: nightDose.medicineId,
        referenceDate: today,
        slot: DoseSlot.night,
        targetStatus: DoseStatus.skipped,
        currentStatus: DoseStatus.taken,
      );
      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(
        snapshot.itemsFor(DoseSlot.night).single.status,
        DoseStatus.skipped,
      );
      expect(snapshot.skippedDoses, 1);

      // Tap Skipped again to reset to Pending
      await repository.toggleDoseStatus(
        medicineId: nightDose.medicineId,
        referenceDate: today,
        slot: DoseSlot.night,
        targetStatus: DoseStatus.skipped,
        currentStatus: DoseStatus.skipped,
      );
      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(
        snapshot.itemsFor(DoseSlot.night).single.status,
        DoseStatus.pending,
      );
    },
  );

  test(
    'deactivates expired finite-duration medicines and cancels notifications while keeping ongoing (চলবে) active',
    () async {
      final startDay = DateTime(2026, 12, 1);
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'short',
            name: 'Azithro 500mg',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.afterMeal,
            durationDays: 3, // Active Dec 1, 2, 3; expired on Dec 4
            confidence: ExtractionConfidence.high,
          ),
          ExtractedMedicine(
            localId: 'ongoing',
            name: 'Bizoran 5/20',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.anytime,
            durationDays: 0, // Ongoing (চলবে)
            confidence: ExtractionConfidence.high,
          ),
        ],
        startDate: startDay,
      );

      final dayFour = DateTime(2026, 12, 4);
      final snapshot = await repository.loadTodaySchedule(
        referenceDate: dayFour,
      );

      expect(snapshot.itemsFor(DoseSlot.morning).length, 1);
      expect(
        snapshot.itemsFor(DoseSlot.morning).single.medicine.name,
        'Bizoran 5/20',
      );
      expect(scheduler.cancelledIds.length, 1);
    },
  );
}
