import 'package:dosca/app/app.dart';
import 'package:dosca/app/providers.dart';
import 'package:dosca/app/theme/app_theme.dart';
import 'package:dosca/data/models/extracted_medicine.dart';
import 'package:dosca/data/models/meal_relation.dart';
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

      expect(find.text('Sergel 20mg'), findsNWidgets(2));
      expect(find.text('0 of 2 taken'), findsOneWidget);

      await tester.tap(find.text('Taken').first);
      await tester.pumpAndSettle();

      expect(find.text('1 of 2 taken'), findsOneWidget);
    },
  );
}
