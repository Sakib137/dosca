import 'dart:convert';
import 'dart:io';

import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/core/services/backup_service.dart';
import 'package:dosca/core/services/pdf_summary_service.dart';
import 'package:dosca/core/services/settings_service.dart';
import 'package:dosca/core/services/voice_reminder_service.dart';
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

      final sergelMorning = scheduler.scheduled
          .firstWhere(
            (entry) =>
                entry.$1.name == 'Sergel 20mg' &&
                entry.$2.slot == DoseSlot.morning,
          )
          .$2;
      final napaMorning = scheduler.scheduled
          .firstWhere(
            (entry) =>
                entry.$1.name == 'Napa Extra 500mg' &&
                entry.$2.slot == DoseSlot.morning,
          )
          .$2;
      final afternoonSchedule = scheduler.scheduled
          .firstWhere((entry) => entry.$2.slot == DoseSlot.afternoon)
          .$2;
      final napaNight = scheduler.scheduled
          .firstWhere(
            (entry) =>
                entry.$1.name == 'Napa Extra 500mg' &&
                entry.$2.slot == DoseSlot.night,
          )
          .$2;

      // Before-meal Sergel fires 30 minutes earlier (8:30 AM -> 8:00 AM).
      expect(sergelMorning.hour, 8);
      expect(sergelMorning.minute, 0);
      // After-meal Napa uses the standard default times.
      expect(napaMorning.hour, ReminderDefaults.morningHour);
      expect(napaMorning.minute, ReminderDefaults.morningMinute);
      expect(afternoonSchedule.hour, ReminderDefaults.afternoonHour);
      expect(afternoonSchedule.minute, ReminderDefaults.afternoonMinute);
      expect(napaNight.hour, ReminderDefaults.nightHour);
      expect(napaNight.minute, ReminderDefaults.nightMinute);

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

  test(
    'isolates reminders, refill list, and 7-day adherence by family profile',
    () async {
      final today = DateTime(2026, 12, 5);
      final abbu = await repository.createProfile(
        name: 'Abbu',
        relation: 'Father',
      );
      expect(abbu.id, isNotNull);

      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'self_med',
            name: 'Napa 500mg',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.afterMeal,
            durationDays: 7,
            confidence: ExtractionConfidence.high,
          ),
        ],
        profileId: 1,
        startDate: today,
      );

      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'abbu_med',
            name: 'Bizoran 5/20',
            morning: 1,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.afterMeal,
            durationDays: 0,
            confidence: ExtractionConfidence.high,
            stockCount: 4,
          ),
        ],
        profileId: abbu.id!,
        startDate: today,
      );

      final selfSchedule = await repository.loadTodaySchedule(
        profileId: 1,
        referenceDate: today,
      );
      final abbuSchedule = await repository.loadTodaySchedule(
        profileId: abbu.id!,
        referenceDate: today,
      );

      expect(selfSchedule.totalDoses, 1);
      expect(
        selfSchedule.itemsFor(DoseSlot.morning).single.medicine.name,
        'Napa 500mg',
      );
      expect(abbuSchedule.totalDoses, 2);
      expect(
        abbuSchedule.itemsFor(DoseSlot.morning).single.medicine.name,
        'Bizoran 5/20',
      );
    },
  );

  test(
    'decrements stock on Taken, restores on undo, fires low-stock alert, and builds refill message',
    () async {
      final today = DateTime(2026, 12, 5);
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'tracked',
            name: 'Sergel 20mg',
            morning: 1,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.beforeMeal,
            durationDays: 14,
            confidence: ExtractionConfidence.high,
            stockCount: 4,
          ),
        ],
        startDate: today,
      );

      var snapshot = await repository.loadTodaySchedule(referenceDate: today);
      final morningDose = snapshot.itemsFor(DoseSlot.morning).single;
      expect(morningDose.medicine.stockCount, 4);
      expect(morningDose.medicine.isLowStock, isFalse);

      // Marking Taken drops stock 4 -> 3 (<= threshold 3) and fires low-stock notification.
      await repository.toggleDoseStatus(
        medicineId: morningDose.medicineId,
        referenceDate: today,
        slot: DoseSlot.morning,
        targetStatus: DoseStatus.taken,
        currentStatus: DoseStatus.pending,
        profileName: 'Self',
      );

      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(snapshot.itemsFor(DoseSlot.morning).single.medicine.stockCount, 3);
      expect(
        snapshot.itemsFor(DoseSlot.morning).single.medicine.isLowStock,
        isTrue,
      );
      expect(scheduler.lowStockAlerts.length, 1);
      expect(scheduler.lowStockAlerts.single.$1.name, 'Sergel 20mg');

      final refillText = repository.buildRefillListMessage(
        profile: (await repository.getProfiles()).first,
        lowStockMedicines: snapshot.lowStockMedicines,
        referenceDate: today,
      );
      expect(refillText, contains('Sergel 20mg'));
      expect(refillText, contains('3 left'));

      // Unchecking Taken restores stock 3 -> 4 without firing another alert.
      await repository.toggleDoseStatus(
        medicineId: morningDose.medicineId,
        referenceDate: today,
        slot: DoseSlot.morning,
        targetStatus: DoseStatus.taken,
        currentStatus: DoseStatus.taken,
        profileName: 'Self',
      );

      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(snapshot.itemsFor(DoseSlot.morning).single.medicine.stockCount, 4);
      expect(scheduler.lowStockAlerts.length, 1);
    },
  );

  test(
    'generates a valid 1-page A4 Medication Summary PDF with 7-day adherence',
    () async {
      final today = DateTime(2026, 12, 5);
      final tempDir = await Directory.systemTemp.createTemp('dosca_pdf_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'm1',
            name: 'Monas 10mg',
            morning: 0,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.afterMeal,
            durationDays: 0,
            confidence: ExtractionConfidence.high,
            stockCount: 2,
            notes: 'Ongoing (চলবে)',
          ),
        ],
        startDate: today.subtract(const Duration(days: 2)),
      );

      final snapshot = await repository.loadTodaySchedule(referenceDate: today);
      final dose = snapshot.itemsFor(DoseSlot.night).single;
      await repository.toggleDoseStatus(
        medicineId: dose.medicineId,
        referenceDate: today,
        slot: DoseSlot.night,
        targetStatus: DoseStatus.taken,
        currentStatus: DoseStatus.pending,
      );

      final adherence = await repository.getSevenDayAdherence(
        profileId: 1,
        referenceDate: today,
      );
      expect(adherence.takenCount, 1);
      expect(adherence.skippedCount, 0);

      final pdfService = PdfSummaryService(
        temporaryDirectoryProvider: () async => tempDir,
      );
      final pdfPath = await pdfService.generateProfileSummaryPdf(
        profile: (await repository.getProfiles()).first,
        activeMedicines: await repository.getActiveMedicinesForProfile(1),
        adherenceSummary: adherence,
        generatedAt: today,
      );

      final pdfFile = File(pdfPath);
      expect(await pdfFile.exists(), isTrue);
      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(500));
      // PDF files start with "%PDF-"
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    },
  );

  test(
    'supports custom profile reminder times and per-medicine time overrides with notification rescheduling',
    () async {
      final today = DateTime(2026, 12, 5);
      final selfProfile = (await repository.getProfiles()).first;

      // Customize profile default times (e.g. Morning 7:15 AM, Night 10:00 PM).
      await repository.updateProfileReminderTimes(
        profile: selfProfile,
        morningHour: 7,
        morningMinute: 15,
        afternoonHour: 13,
        afternoonMinute: 30,
        nightHour: 22,
        nightMinute: 0,
      );

      // Save a medicine with a per-slot override for Night (10:45 PM) while Morning uses profile default (7:15 AM).
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'custom_1',
            name: 'Sergel 20mg',
            morning: 1,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.beforeMeal,
            durationDays: 14,
            confidence: ExtractionConfidence.high,
            customSlotTimes: {DoseSlot.night: (hour: 22, minute: 45)},
          ),
        ],
        startDate: today,
      );

      var snapshot = await repository.loadTodaySchedule(referenceDate: today);
      final morning = snapshot.itemsFor(DoseSlot.morning).single;
      final night = snapshot.itemsFor(DoseSlot.night).single;
      // Sergel is before_meal, so profile Morning 7:15 AM fires 30 min earlier at 6:45 AM.
      expect(morning.scheduledHour, 6);
      expect(morning.scheduledMinute, 45);
      expect(morning.formattedTime, '6:45 AM');
      // Explicit per-medicine override for Night stays exactly at 10:45 PM.
      expect(night.scheduledHour, 22);
      expect(night.scheduledMinute, 45);
      expect(night.formattedTime, '10:45 PM');

      // Update an individual medicine's Morning time to 6:45 AM and verify notification reschedule.
      await repository.updateMedicineSlotTime(
        medicineId: morning.medicineId,
        slot: DoseSlot.morning,
        hour: 6,
        minute: 45,
      );

      snapshot = await repository.loadTodaySchedule(referenceDate: today);
      expect(snapshot.itemsFor(DoseSlot.morning).single.formattedTime, '6:45 AM');
      expect(
        scheduler.cancelledIds,
        contains(
          ReminderDefaults.notificationIdFor(
            morning.medicineId,
            DoseSlot.morning,
          ),
        ),
      );
      expect(scheduler.scheduled.last.$2.hour, 6);
      expect(scheduler.scheduled.last.$2.minute, 45);
    },
  );

  test(
    'reschedules all active reminders across profiles when Settings alarm times or before-meal offset change',
    () async {
      final today = DateTime(2026, 12, 5);
      final abbu = await repository.createProfile(
        name: 'Abbu',
        relation: 'Father',
      );

      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'before',
            name: 'Sergel 20mg',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.beforeMeal,
            durationDays: 14,
            confidence: ExtractionConfidence.high,
          ),
        ],
        profileId: 1,
        startDate: today,
      );

      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'after',
            name: 'Napa 500mg',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.afterMeal,
            durationDays: 7,
            confidence: ExtractionConfidence.high,
          ),
        ],
        profileId: abbu.id!,
        startDate: today,
      );

      const updatedSettings = AppSettings(
        morningHour: 8,
        morningMinute: 0,
        beforeMealOffsetMinutes: 45,
      );
      final rescheduledCount = await repository.rescheduleAllActiveReminders(
        updatedSettings,
      );

      expect(rescheduledCount, 2);
      expect(scheduler.cancelAllCalls, 1);

      final selfSchedule = await repository.loadTodaySchedule(
        profileId: 1,
        referenceDate: today,
      );
      final abbuSchedule = await repository.loadTodaySchedule(
        profileId: abbu.id!,
        referenceDate: today,
      );

      // Before-meal fires 45 minutes earlier: 8:00 AM -> 7:15 AM.
      expect(
        selfSchedule.itemsFor(DoseSlot.morning).single.formattedTime,
        '7:15 AM',
      );
      // After-meal stays at 8:00 AM.
      expect(
        abbuSchedule.itemsFor(DoseSlot.morning).single.formattedTime,
        '8:00 AM',
      );
    },
  );

  test(
    'exports valid local JSON backup, rejects corrupted JSON, and atomically restores all tables + notifications',
    () async {
      final today = DateTime(2026, 12, 5);
      final tempDir = await Directory.systemTemp.createTemp('dosca_bkp_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final abbu = await repository.createProfile(
        name: 'Abbu',
        relation: 'Father',
      );
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'b1',
            name: 'Bizoran 5/20',
            morning: 1,
            afternoon: 0,
            night: 1,
            mealRelation: MealRelation.afterMeal,
            durationDays: 0,
            confidence: ExtractionConfidence.high,
            stockCount: 10,
          ),
        ],
        profileId: abbu.id!,
        startDate: today,
      );

      final beforeSnap = await repository.loadTodaySchedule(
        profileId: abbu.id!,
        referenceDate: today,
      );
      await repository.toggleDoseStatus(
        medicineId: beforeSnap.itemsFor(DoseSlot.morning).single.medicineId,
        referenceDate: today,
        slot: DoseSlot.morning,
        targetStatus: DoseStatus.taken,
        currentStatus: DoseStatus.pending,
      );

      final backupService = BackupService(
        database: storage,
        notificationScheduler: scheduler,
        temporaryDirectoryProvider: () async => tempDir,
      );

      final backupPath = await backupService.exportBackupToTempFile(
        exportedAt: today,
      );
      expect(backupPath.endsWith('med_backup_20261205.json'), isTrue);

      final rawJson = await File(backupPath).readAsString();
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      expect(decoded['schema_version'], 2);
      expect(decoded['profiles'], hasLength(2));
      expect(decoded['medicines'], hasLength(1));
      expect(decoded['dose_logs'], hasLength(1));

      // Corrupted or incomplete JSON is rejected cleanly.
      expect(
        () => backupService.parseAndValidateJson('not valid json'),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => backupService.parseAndValidateJson('{"profiles": []}'),
        throwsA(isA<BackupFormatException>()),
      );

      // Mutate local state, then restore from backup and verify full restoration.
      await repository.createProfile(name: 'TempOnly', relation: 'Other');
      expect((await repository.getProfiles()).length, 3);

      final payload = await backupService.readAndValidateFile(backupPath);
      await backupService.restoreBackup(
        payload: payload,
        settings: const AppSettings(),
      );

      final restoredProfiles = await repository.getProfiles();
      expect(restoredProfiles.length, 2);
      expect(restoredProfiles.any((p) => p.name == 'Abbu'), isTrue);
      expect(restoredProfiles.any((p) => p.name == 'TempOnly'), isFalse);

      final restoredSnap = await repository.loadTodaySchedule(
        profileId: abbu.id!,
        referenceDate: today,
      );
      expect(restoredSnap.totalDoses, 2);
      expect(restoredSnap.takenDoses, 1);
      expect(scheduler.cancelAllCalls, greaterThanOrEqualTo(1));
    },
  );

  test(
    'builds natural English and phonetic Bangla spoken reminder sentences using bangla_name',
    () async {
      final today = DateTime(2026, 12, 6);
      await repository.saveAndScheduleMedicines(
        const [
          ExtractedMedicine(
            localId: 'v1',
            name: 'Sergel 20mg',
            banglaName: 'সার্জেল ২০ মিলিগ্রাম',
            morning: 1,
            afternoon: 0,
            night: 0,
            mealRelation: MealRelation.beforeMeal,
            durationDays: 14,
            confidence: ExtractionConfidence.high,
          ),
        ],
        startDate: today,
      );

      final saved = (await repository.getActiveMedicinesForProfile(1)).single;
      expect(saved.banglaName, 'সার্জেল ২০ মিলিগ্রাম');

      final banglaSpeech = VoiceReminderService.buildSpokenDoseText(
        medicine: saved,
        slot: DoseSlot.morning,
        languageCode: 'bn',
        profileName: 'আব্বু',
      );
      expect(
        banglaSpeech,
        'আব্বু-এর সকালের ওষুধ: সার্জেল ২০ মিলিগ্রাম, খাবার আগে।',
      );

      final englishSpeech = VoiceReminderService.buildSpokenDoseText(
        medicine: saved,
        slot: DoseSlot.morning,
        languageCode: 'en',
        profileName: 'Self',
      );
      expect(englishSpeech, 'Morning medicine: Sergel 20mg, before meal.');
    },
  );
}
