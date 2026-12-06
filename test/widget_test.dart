import 'package:dosca/app/app.dart';
import 'package:dosca/app/providers.dart';
import 'package:dosca/app/theme/app_theme.dart';
import 'package:dosca/core/constants/reminder_defaults.dart';
import 'package:dosca/data/models/extracted_medicine.dart';
import 'package:dosca/data/models/meal_relation.dart';
import 'package:dosca/data/models/medicine.dart';
import 'package:dosca/features/reminders/view_models/today_reminders_view_model.dart';
import 'package:dosca/features/review/view_models/review_confirm_view_model.dart';
import 'package:dosca/features/review/views/review_confirm_screen.dart';
import 'package:dosca/features/scan/views/scan_crop_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  testWidgets(
    'Home screen renders empty state and opens Scan & Crop screen with privacy helper text',
    (tester) async {
      final storage = InMemoryMedicineStorage();
      final scheduler = FakeNotificationScheduler();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(storage),
            notificationSchedulerProvider.overrideWithValue(scheduler),
          ],
          child: const DoscaApp(),
        ),
      );
      // Splash screen renders Dosca branding on startup before transitioning to Home.
      expect(find.text('Dosca'), findsOneWidget);
      expect(
        find.text('Offline Prescription & Medicine Reminder'),
        findsOneWidget,
      );

      await tester.pumpAndSettle();

      expect(find.text("Today's Reminders"), findsOneWidget);
      expect(find.text('No medicine reminders yet'), findsOneWidget);

      // Tap (+) FAB to open bottom sheet with Scan Prescription & Add Manually
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Scan Prescription'), findsOneWidget);
      expect(find.text('Add Manually'), findsOneWidget);

      await tester.tap(find.text('Scan Prescription'));
      await tester.pumpAndSettle();

      expect(find.text('Scan Prescription'), findsOneWidget);
      expect(find.text(ScanCropScreen.cropHelperText), findsOneWidget);
      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
    },
  );

  testWidgets(
    'Review & Confirm highlights low-confidence cards, saves reminders, and shows Taken/Skipped checklist on Home',
    (tester) async {
      final storage = InMemoryMedicineStorage();
      final scheduler = FakeNotificationScheduler();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(storage),
          notificationSchedulerProvider.overrideWithValue(scheduler),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(reviewConfirmViewModelProvider.notifier)
          .loadDrafts(const [
            ExtractedMedicine(
              localId: 'm1',
              name: 'Sergel 20mg',
              morning: 1,
              afternoon: 0,
              night: 1,
              mealRelation: MealRelation.beforeMeal,
              durationDays: 14,
              confidence: ExtractionConfidence.low,
              notes: 'Handwritten dose — verify',
            ),
          ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ReviewConfirmScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Disclaimer banner & amber low-confidence highlight
      expect(find.text(ReviewConfirmScreen.safetyDisclaimer), findsOneWidget);
      expect(find.text('Low confidence — double-check'), findsOneWidget);
      expect(find.text('1+0+1'), findsOneWidget);
      expect(find.text('Total Tablets/Units Bought'), findsOneWidget);
      expect(find.text('Attach Pill/Strip Photo'), findsOneWidget);

      final lowConfidenceCard = tester.widget<Card>(find.byType(Card).first);
      final cardShape = lowConfidenceCard.shape! as RoundedRectangleBorder;
      expect(cardShape.side.color, AppTheme.lowConfidenceBorder);

      // Save & Schedule persists and schedules Morning + Night alarms
      await tester.tap(find.text('Save & Schedule'));
      await tester.pumpAndSettle();

      expect(scheduler.scheduled.length, 2);

      // Verify persisted doses appear on Home screen and Taken toggle works
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DoscaApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sergel 20mg'), findsAtLeastNWidgets(1));
      expect(find.text('0 of 2 taken'), findsOneWidget);
      // Before-meal Sergel fires 30 min earlier by default: 8:30 AM -> 8:00 AM.
      expect(find.text('8:00 AM'), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Taken').first);
      await tester.pumpAndSettle();

      expect(find.text('1 of 2 taken'), findsOneWidget);

      // Tap Night filter pill to focus only on Night doses (zero scrolling needed)
      await tester.tap(find.text('Night'));
      await tester.pumpAndSettle();
      expect(find.text('Night (রাত)'), findsOneWidget);
      expect(find.text('9:00 PM'), findsAtLeastNWidgets(1));
      expect(find.text('Morning (সকাল)'), findsNothing);
    },
  );

  testWidgets(
    'Home screen supports adding/switching family profiles and shows Low Stock badge without crashing on missing pill photo',
    (tester) async {
      final storage = InMemoryMedicineStorage();
      final scheduler = FakeNotificationScheduler();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(storage),
          notificationSchedulerProvider.overrideWithValue(scheduler),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DoscaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Default Self chip and Add chip are shown.
      expect(find.text('Self'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Add'), findsOneWidget);
      expect(find.byTooltip('Export PDF'), findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);

      // Tap "+ Add" chip to create a new profile "Abbu" (Father).
      await tester.tap(find.widgetWithText(ActionChip, 'Add'));
      await tester.pumpAndSettle();

      expect(find.text('Add Family Profile'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Abbu');
      await tester.enterText(find.byType(TextField).last, 'Father');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      expect(find.text('Abbu (Father)'), findsOneWidget);

      // Save a low-stock medicine with a non-existent pill photo path under Abbu (id 2)
      // to verify Low Stock badge, Refill button, and missing-file resilience.
      final now = DateTime.now();
      await storage.insertMedicinesWithSchedules([
        Medicine(
          profileId: 2,
          name: 'Bizoran 5/20',
          morning: 1,
          afternoon: 0,
          night: 0,
          mealRelation: MealRelation.afterMeal,
          durationDays: 0,
          startDate: ReminderDefaults.formatDateKey(now),
          pillImagePath: '/nonexistent/path/pill_strip.jpg',
          stockCount: 2,
          lowStockThreshold: 3,
          createdAt: now,
        ),
      ]);
      await container.read(todayRemindersProvider.notifier).refresh();
      await tester.pumpAndSettle();

      expect(find.text('Bizoran 5/20'), findsOneWidget);
      expect(find.text('Low Stock (2 left)'), findsOneWidget);
      expect(find.text('Refill (1)'), findsOneWidget);

      // Switching back to Self isolates reminders per profile.
      await tester.tap(find.text('Self'));
      await tester.pumpAndSettle();
      expect(find.text('Bizoran 5/20'), findsNothing);
      expect(find.text('No medicine reminders yet'), findsOneWidget);
    },
  );

  testWidgets(
    'Add Manually saves medicine without Gemini and Settings toggles Bangla live across screens',
    (tester) async {
      final storage = InMemoryMedicineStorage();
      final scheduler = FakeNotificationScheduler();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(storage),
            notificationSchedulerProvider.overrideWithValue(scheduler),
          ],
          child: const DoscaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Add Manually via FAB bottom sheet
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Manually'));
      await tester.pumpAndSettle();

      expect(find.text('Add Manually'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Medicine Name'),
        'Napa Extra 500mg',
      );
      await tester.tap(find.text('Save & Schedule'));
      await tester.pumpAndSettle();

      expect(find.text('Napa Extra 500mg'), findsAtLeastNWidgets(1));

      // 2. Open Settings and toggle Language to Bangla (বাংলা)
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Reminder Mode'), findsOneWidget);
      expect(find.text('Message Only'), findsOneWidget);
      expect(find.text('Voice Only'), findsOneWidget);
      expect(find.text('Both'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('সেটিংস'), findsOneWidget);
      expect(find.text('রিমাইন্ডার মোড'), findsOneWidget);

      // Scroll down to verify Alarm Times and Backup & Restore cards translate live.
      await tester.drag(find.byType(ListView), const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('অ্যালার্মের সময়'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('ব্যাকআপ ও রিস্টোর'), findsOneWidget);

      // Navigate back to Home and verify Bangla updates live without restarting
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('আজকের ওষুধের রিমাইন্ডার'), findsOneWidget);
      expect(find.text('খাওয়া হয়েছে'), findsAtLeastNWidgets(1));
    },
  );

  testWidgets(
    'Per-card speaker button and Tap-to-Speak notification speak phonetic bangla_name and respect ReminderMode',
    (tester) async {
      final storage = InMemoryMedicineStorage();
      final scheduler = FakeNotificationScheduler();
      final speaker = FakeVoiceSpeaker();
      final now = DateTime.now();

      final savedEntries = await storage.insertMedicinesWithSchedules([
        Medicine(
          profileId: 1,
          name: 'Sergel 20mg',
          banglaName: 'সার্জেল ২০ মিলিগ্রাম',
          morning: 1,
          afternoon: 0,
          night: 0,
          mealRelation: MealRelation.beforeMeal,
          durationDays: 14,
          startDate: ReminderDefaults.formatDateKey(now),
          createdAt: now,
        ),
      ]);
      final medId = savedEntries.single.medicine.id!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(storage),
            notificationSchedulerProvider.overrideWithValue(scheduler),
            voiceSpeakerProvider.overrideWithValue(speaker),
          ],
          child: const DoscaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Default mode is Both -> per-card speaker button is visible and speaks on tap.
      final speakerFinder = find.byTooltip('Listen to medicine reminder');
      expect(speakerFinder, findsOneWidget);
      await tester.tap(speakerFinder);
      await tester.pumpAndSettle();

      expect(speaker.spokenUtterances.length, 1);
      expect(speaker.spokenUtterances.last.$1, contains('Sergel 20mg'));

      // Tap-to-Speak notification payload speaks automatically when voice is enabled.
      scheduler.emitNotificationTap('$medId:morning');
      await tester.pumpAndSettle();
      expect(speaker.spokenUtterances.length, 2);

      // Switch to Message Only in Settings -> hides speaker button & suppresses Tap-to-Speak.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Message Only'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byTooltip('Listen to medicine reminder'), findsNothing);
      scheduler.emitNotificationTap('$medId:morning');
      await tester.pumpAndSettle();
      expect(speaker.spokenUtterances.length, 2);
    },
  );
}
