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

import 'fakes.dart';

void main() {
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
      await tester.pumpAndSettle();

      expect(find.text("Today's Reminders"), findsOneWidget);
      expect(find.text('No medicine reminders yet'), findsOneWidget);

      // Tap (+) FAB to open Screen 1: Scan & Crop
      await tester.tap(find.byType(FloatingActionButton));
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
      expect(find.text('8:30 AM'), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Taken').first);
      await tester.pumpAndSettle();

      expect(find.text('1 of 2 taken'), findsOneWidget);

      // Scroll down to verify the Night dose is also scheduled and visible.
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Night (রাত)'), findsOneWidget);
      expect(find.text('9:30 PM'), findsAtLeastNWidgets(1));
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
      expect(find.text('Add'), findsOneWidget);
      expect(find.byTooltip('Reminder Times'), findsOneWidget);
      expect(find.byTooltip('Export PDF'), findsOneWidget);

      // Opening Reminder Times dialog shows Morning, Afternoon, and Night times.
      await tester.tap(find.byTooltip('Reminder Times'));
      await tester.pumpAndSettle();
      expect(find.text('Reminder Times'), findsOneWidget);
      expect(find.text('8:30 AM'), findsOneWidget);
      expect(find.text('2:00 PM'), findsOneWidget);
      expect(find.text('9:30 PM'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Tap "+ Add" to create a new profile "Abbu" (Father).
      await tester.tap(find.text('Add'));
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
}
