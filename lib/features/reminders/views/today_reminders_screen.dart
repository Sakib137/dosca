import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/reminder_defaults.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/today_dose_item.dart';
import '../../../data/repositories/medicine_repository.dart';
import '../../scan/views/scan_crop_screen.dart';
import '../view_models/today_reminders_view_model.dart';
import '../widgets/slot_section_card.dart';

/// Screen 3 (Home): Daily medicine checklist grouped by Morning, Afternoon,
/// and Night, backed offline by SQLite, with a (+) FAB to scan a prescription.
class TodayRemindersScreen extends ConsumerWidget {
  const TodayRemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheduleAsync = ref.watch(todayRemindersProvider);
    final today = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Today's Reminders"),
            Text(
              ReminderDefaults.formatDisplayDate(today),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: scheduleAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 44,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 12),
                Text(
                  'Could not load reminders',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  error.toString(),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.read(todayRemindersProvider.notifier).refresh(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (snapshot) => _RemindersBody(
          snapshot: snapshot,
          onRefresh: () => ref.read(todayRemindersProvider.notifier).refresh(),
          onStopMedicine: (item) => _confirmStopMedicine(context, ref, item),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openScanScreen(context),
        icon: const Icon(Icons.add),
        label: const Text('Scan Rx'),
        tooltip: 'Scan a new prescription',
      ),
    );
  }

  void _openScanScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ScanCropScreen(),
      ),
    );
  }

  Future<void> _confirmStopMedicine(
    BuildContext context,
    WidgetRef ref,
    TodayDoseItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop reminder?'),
        content: Text(
          'Stop daily reminders for "${item.medicine.name}"? All scheduled notifications for this medicine will be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('Stop'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref
          .read(todayRemindersProvider.notifier)
          .stopMedicine(item.medicineId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Stopped reminders for ${item.medicine.name}.'),
          ),
        );
      }
    }
  }
}

class _RemindersBody extends ConsumerWidget {
  const _RemindersBody({
    required this.snapshot,
    required this.onRefresh,
    required this.onStopMedicine,
  });

  final TodayScheduleSnapshot snapshot;
  final Future<void> Function() onRefresh;
  final Future<void> Function(TodayDoseItem item) onStopMedicine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (snapshot.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 96),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.medication_outlined,
                      size: 36,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No medicine reminders yet',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap "+ Scan Rx" below to scan a printed or handwritten prescription. Saved reminders work completely offline.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final progress = snapshot.totalDoses == 0
        ? 0.0
        : snapshot.takenDoses / snapshot.totalDoses;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Daily Progress',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${snapshot.takenDoses} of ${snapshot.totalDoses} taken',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 8,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final slot in DoseSlot.values) ...[
            SlotSectionCard(
              slot: slot,
              items: snapshot.itemsFor(slot),
              onToggleStatus: (item, status) {
                ref
                    .read(todayRemindersProvider.notifier)
                    .toggleDoseStatus(item, status);
              },
              onStopMedicine: onStopMedicine,
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}
