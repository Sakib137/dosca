import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/reminder_defaults.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/notification_service.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/medicine.dart';
import '../../../data/models/profile.dart';
import '../../../data/models/today_dose_item.dart';
import '../../../data/repositories/medicine_repository.dart';
import '../../review/view_models/review_confirm_view_model.dart';
import '../../review/views/review_confirm_screen.dart';
import '../../scan/views/scan_crop_screen.dart';
import '../../settings/views/settings_screen.dart';
import '../view_models/today_reminders_view_model.dart';
import '../widgets/slot_section_card.dart';

/// Screen 3 (Home): Daily medicine checklist grouped by Morning, Afternoon,
/// and Night, backed offline by SQLite, with multi-profile family switcher,
/// pill strip thumbnails, low-stock refill sharing, and 1-tap PDF export.
class TodayRemindersScreen extends ConsumerStatefulWidget {
  const TodayRemindersScreen({super.key});

  @override
  ConsumerState<TodayRemindersScreen> createState() =>
      _TodayRemindersScreenState();
}

class _TodayRemindersScreenState extends ConsumerState<TodayRemindersScreen> {
  bool _isExportingPdf = false;
  StreamSubscription<String>? _notificationTapSub;

  /// `null` shows all slots with medicines; selecting a specific [DoseSlot]
  /// focuses the list on just Morning, Afternoon, or Night.
  DoseSlot? _selectedSlotFilter;

  @override
  void initState() {
    super.initState();
    final scheduler = ref.read(notificationSchedulerProvider);
    _notificationTapSub = scheduler.onNotificationTap.listen(
      _handleNotificationTapPayload,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final launchPayload = scheduler.consumeInitialLaunchPayload();
      if (launchPayload != null) {
        _handleNotificationTapPayload(launchPayload);
      }
    });
  }

  @override
  void dispose() {
    _notificationTapSub?.cancel();
    super.dispose();
  }

  Future<void> _handleNotificationTapPayload(String payload) async {
    final parsed = LocalNotificationService.parseDosePayload(payload);
    if (parsed == null) return;

    final settings = ref.read(settingsProvider);
    if (!settings.reminderMode.isVoiceEnabled) return;

    final repository = ref.read(medicineRepositoryProvider);
    final medicine = await repository.getMedicineById(parsed.medicineId);
    if (medicine == null || !mounted) return;

    // Switch to the medicine's family profile so the user sees the matching card.
    ref.read(activeProfileIdProvider.notifier).selectProfile(medicine.profileId);

    final profiles = await repository.getProfiles();
    final profileName = profiles
        .where((p) => p.id == medicine.profileId)
        .map((p) => p.name)
        .firstOrNull;

    await ref
        .read(voiceSpeakerProvider)
        .speakMedicineDose(
          medicine: medicine,
          slot: parsed.slot,
          languageCode: settings.languageCode,
          profileName: profileName,
        );
  }

  Future<void> _speakDoseItem(TodayDoseItem item) async {
    final settings = ref.read(settingsProvider);
    final activeProfile = ref.read(activeProfileProvider);
    await ref
        .read(voiceSpeakerProvider)
        .speakMedicineDose(
          medicine: item.medicine,
          slot: item.slot,
          languageCode: settings.languageCode,
          profileName: activeProfile.name,
        );
  }

  DoseSlot _currentTimeOfDaySlot(DateTime now) {
    if (now.hour < 12) return DoseSlot.morning;
    if (now.hour < 17) return DoseSlot.afternoon;
    return DoseSlot.night;
  }

  @override
  Widget build(BuildContext context) {
    final scheduleAsync = ref.watch(todayRemindersProvider);
    final profilesAsync = ref.watch(profilesProvider);
    final activeProfileId = ref.watch(activeProfileIdProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(appStringsProvider);
    final snapshotData = scheduleAsync.asData?.value;
    final hasLowStock = snapshotData?.hasLowStock ?? false;
    final lowStockCount = snapshotData?.lowStockMedicines.length ?? 0;
    final today = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.todaysReminders),
            Text(
              ReminderDefaults.formatDisplayDate(today),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (hasLowStock)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton.icon(
                onPressed: () => _shareRefillList(snapshotData!),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF92400E),
                  backgroundColor: const Color(0xFFFEF3C7),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.shopping_bag_outlined, size: 17),
                label: Text(
                  s.refillCountButton(lowStockCount),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: s.exportPdf,
            onPressed: _isExportingPdf ? null : _exportSummaryPdf,
            icon: _isExportingPdf
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: s.settings,
            onPressed: _openSettingsScreen,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          _ProfileChipBar(
            profiles: profilesAsync.asData?.value ??
                const [
                  Profile(
                    id: Profile.defaultProfileId,
                    name: 'Self',
                    relation: 'Self',
                  ),
                ],
            activeProfileId: activeProfileId,
            addLabel: s.addButton,
            onSelectProfile: (id) {
              ref.read(activeProfileIdProvider.notifier).selectProfile(id);
            },
            onAddProfile: _showAddProfileDialog,
          ),
          Expanded(
            child: scheduleAsync.when(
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
                        s.couldNotLoadReminders,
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
                        child: Text(s.retry),
                      ),
                    ],
                  ),
                ),
              ),
              data: (snapshot) => _RemindersBody(
                activeProfile: activeProfile,
                snapshot: snapshot,
                strings: s,
                selectedSlot: _selectedSlotFilter,
                currentTimeSlot: _currentTimeOfDaySlot(today),
                onSelectSlot: (slot) {
                  setState(() => _selectedSlotFilter = slot);
                },
                onRefresh: () =>
                    ref.read(todayRemindersProvider.notifier).refresh(),
                onStopMedicine: (item) => _confirmStopMedicine(item),
                onPreviewPillImage: _showPillImagePreview,
                onEditMedicine: (item) => _showEditMedicineDialog(item.medicine),
                onEditSlotTime: () => _showReminderTimesDialog(activeProfile),
                onEditDoseTime: _pickIndividualDoseTime,
                onSpeakDose: settings.reminderMode.isVoiceEnabled
                    ? _speakDoseItem
                    : null,
                onShareRefillList: () => _shareRefillList(snapshot),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddMedicineOptionsSheet,
        icon: const Icon(Icons.add),
        label: Text(s.addMedicineFab),
        tooltip: s.addMedicineTooltip,
      ),
    );
  }

  void _openSettingsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(),
      ),
    );
  }

  Future<void> _showAddMedicineOptionsSheet() async {
    final s = ref.read(appStringsProvider);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: CircleAvatar(
                  backgroundColor: Theme.of(
                    sheetContext,
                  ).colorScheme.primaryContainer,
                  child: Icon(
                    Icons.document_scanner_outlined,
                    color: Theme.of(sheetContext).colorScheme.primary,
                  ),
                ),
                title: Text(
                  s.scanPrescription,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(s.scanPrescriptionSubtitle),
                onTap: () => Navigator.of(sheetContext).pop('scan'),
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFE0F2FE),
                  child: const Icon(
                    Icons.edit_note_outlined,
                    color: Color(0xFF0369A1),
                  ),
                ),
                title: Text(
                  s.addManually,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(s.addManuallySubtitle),
                onTap: () => Navigator.of(sheetContext).pop('manual'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || choice == null) return;

    if (choice == 'scan') {
      _openScanScreen();
    } else if (choice == 'manual') {
      _openManualEntryScreen();
    }
  }

  void _openScanScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ScanCropScreen(),
      ),
    );
  }

  void _openManualEntryScreen() {
    ref.read(reviewConfirmViewModelProvider.notifier).startManualEntry();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ReviewConfirmScreen(),
      ),
    );
  }

  Future<void> _showReminderTimesDialog(Profile profile) async {
    final result = await showDialog<
      ({
        int morningHour,
        int morningMinute,
        int afternoonHour,
        int afternoonMinute,
        int nightHour,
        int nightMinute,
        bool applyToExisting,
      })
    >(
      context: context,
      builder: (_) => _ReminderTimesDialog(profile: profile),
    );

    if (result == null) return;

    try {
      await ref
          .read(profilesProvider.notifier)
          .updateReminderTimes(
            profile: profile,
            morningHour: result.morningHour,
            morningMinute: result.morningMinute,
            afternoonHour: result.afternoonHour,
            afternoonMinute: result.afternoonMinute,
            nightHour: result.nightHour,
            nightMinute: result.nightMinute,
            applyToExisting: result.applyToExisting,
          );
      await ref.read(todayRemindersProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.applyToExisting
                  ? 'Updated reminder times for ${profile.name} and rescheduled active reminders.'
                  : 'Saved default reminder times for ${profile.name}.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update reminder times: $error')),
        );
      }
    }
  }

  Future<void> _pickIndividualDoseTime(TodayDoseItem item) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: item.scheduledHour,
        minute: item.scheduledMinute,
      ),
      helpText: '${item.medicine.name} — ${item.slot.label}',
    );
    if (picked == null) return;

    try {
      await ref
          .read(todayRemindersProvider.notifier)
          .updateDoseTime(
            item: item,
            hour: picked.hour,
            minute: picked.minute,
          );
      if (mounted) {
        final formatted = ReminderDefaults.formatTimeOfDay(
          picked.hour,
          picked.minute,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Rescheduled ${item.medicine.name} (${item.slot.label}) to $formatted.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change reminder time: $error')),
        );
      }
    }
  }

  Future<void> _showAddProfileDialog() async {
    final s = ref.read(appStringsProvider);
    final result = await showDialog<({String name, String relation})>(
      context: context,
      builder: (_) => _AddProfileDialog(strings: s),
    );

    if (result == null) return;

    try {
      final created = await ref
          .read(profilesProvider.notifier)
          .addProfile(name: result.name, relation: result.relation);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ref.read(appStringsProvider).switchedToProfile(created.name),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add profile: $error')),
        );
      }
    }
  }

  Future<void> _shareRefillList(TodayScheduleSnapshot snapshot) async {
    final lowStock = snapshot.lowStockMedicines;
    final profile = ref.read(activeProfileProvider);
    final s = ref.read(appStringsProvider);

    if (lowStock.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.noLowStockMessage(profile.name)),
          ),
        );
      }
      return;
    }

    final message = ref
        .read(medicineRepositoryProvider)
        .buildRefillListMessage(
          profile: profile,
          lowStockMedicines: lowStock,
          referenceDate: snapshot.referenceDate,
        );

    try {
      await SharePlus.instance.share(
        ShareParams(
          text: message,
          subject: 'Medicine Refill List - ${profile.name}',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share refill list: $error')),
        );
      }
    }
  }

  Future<void> _exportSummaryPdf() async {
    setState(() => _isExportingPdf = true);
    try {
      final pdfPath = await ref
          .read(todayRemindersProvider.notifier)
          .generateActiveProfileSummaryPdf();

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(pdfPath)],
          text: 'Medication Summary',
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export PDF summary: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isExportingPdf = false);
      }
    }
  }

  void _showPillImagePreview(String imagePath) {
    final file = File(imagePath);
    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pill strip photo file is no longer available.'),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.file(
                  file,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 48,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: SafeArea(
                child: IconButton.filled(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditMedicineDialog(Medicine medicine) async {
    final updated = await showDialog<Medicine>(
      context: context,
      builder: (_) => _EditMedicineDialog(
        medicine: medicine,
        onPickPillPhoto: (source) => ref
            .read(imageCaptureServiceProvider)
            .pickAndSavePillImage(source: source),
      ),
    );

    if (updated != null) {
      await ref.read(todayRemindersProvider.notifier).updateMedicine(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated ${updated.name}.')),
        );
      }
    }
  }

  Future<void> _confirmStopMedicine(TodayDoseItem item) async {
    final s = ref.read(appStringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.stopReminderTitle),
        content: Text(s.stopReminderBody(item.medicine.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: Text(s.stop),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref
          .read(todayRemindersProvider.notifier)
          .stopMedicine(item.medicineId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.stoppedRemindersFor(item.medicine.name)),
          ),
        );
      }
    }
  }
}

class _ProfileChipBar extends StatelessWidget {
  const _ProfileChipBar({
    required this.profiles,
    required this.activeProfileId,
    required this.addLabel,
    required this.onSelectProfile,
    required this.onAddProfile,
  });

  final List<Profile> profiles;
  final int activeProfileId;
  final String addLabel;
  final ValueChanged<int> onSelectProfile;
  final VoidCallback onAddProfile;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 54,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppTheme.cardBorder)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        itemCount: profiles.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == profiles.length) {
            return ActionChip(
              avatar: Icon(Icons.add, size: 17, color: colorScheme.primary),
              label: Text(addLabel),
              visualDensity: VisualDensity.compact,
              onPressed: onAddProfile,
            );
          }

          final profile = profiles[index];
          final profileId = profile.id ?? Profile.defaultProfileId;
          final isSelected = profileId == activeProfileId;
          final showRelation =
              profile.relation.isNotEmpty &&
              profile.relation.toLowerCase() != profile.name.toLowerCase();

          return ChoiceChip(
            label: Text(
              showRelation
                  ? '${profile.name} (${profile.relation})'
                  : profile.name,
            ),
            selected: isSelected,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSelectProfile(profileId),
          );
        },
      ),
    );
  }
}

class _RemindersBody extends ConsumerWidget {
  const _RemindersBody({
    required this.activeProfile,
    required this.snapshot,
    required this.strings,
    required this.selectedSlot,
    required this.currentTimeSlot,
    required this.onSelectSlot,
    required this.onRefresh,
    required this.onStopMedicine,
    required this.onPreviewPillImage,
    required this.onEditMedicine,
    required this.onEditSlotTime,
    required this.onEditDoseTime,
    this.onSpeakDose,
    required this.onShareRefillList,
  });

  final Profile activeProfile;
  final TodayScheduleSnapshot snapshot;
  final AppStrings strings;
  final DoseSlot? selectedSlot;
  final DoseSlot currentTimeSlot;
  final ValueChanged<DoseSlot?> onSelectSlot;
  final Future<void> Function() onRefresh;
  final Future<void> Function(TodayDoseItem item) onStopMedicine;
  final ValueChanged<String> onPreviewPillImage;
  final Future<void> Function(TodayDoseItem item) onEditMedicine;
  final VoidCallback onEditSlotTime;
  final Future<void> Function(TodayDoseItem item) onEditDoseTime;
  final Future<void> Function(TodayDoseItem item)? onSpeakDose;
  final VoidCallback onShareRefillList;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = strings;
    if (snapshot.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 96),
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
                    s.noMedicinesYet,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.emptyRemindersHint(activeProfile.name),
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
    final lowStockCount = snapshot.lowStockMedicines.length;

    // In "All" mode, show only slots that actually have medicines so blank
    // cards never clutter the screen; when a specific slot tab is chosen,
    // show just that single slot cleanly.
    final visibleSlots = selectedSlot != null
        ? [selectedSlot!]
        : [
            for (final slot in DoseSlot.values)
              if (snapshot.itemsFor(slot).isNotEmpty) slot,
          ];

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          if (snapshot.hasLowStock) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.lowConfidenceSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.lowConfidenceBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFB45309),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.lowStockBanner(lowStockCount, activeProfile.name),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onShareRefillList,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF92400E),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(s.refillList),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Compact Daily Progress + Time-of-Day Filter Bar
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        s.dailyProgress,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        s.takenOfTotal(snapshot.takenDoses, snapshot.totalDoses),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 7,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SlotFilterBar(
                    strings: s,
                    snapshot: snapshot,
                    selectedSlot: selectedSlot,
                    currentTimeSlot: currentTimeSlot,
                    onSelectSlot: onSelectSlot,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          for (final slot in visibleSlots) ...[
            SlotSectionCard(
              slot: slot,
              items: snapshot.itemsFor(slot),
              strings: s,
              isCurrentTimeSlot: slot == currentTimeSlot,
              slotTimeLabel: activeProfile.formattedTimeForSlot(slot),
              onEditSlotTime: onEditSlotTime,
              onEditDoseTime: onEditDoseTime,
              onToggleStatus: (item, status) {
                ref
                    .read(todayRemindersProvider.notifier)
                    .toggleDoseStatus(item, status);
              },
              onStopMedicine: onStopMedicine,
              onPreviewPillImage: onPreviewPillImage,
              onEditMedicine: onEditMedicine,
              onSpeakDose: onSpeakDose,
            ),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}

class _SlotFilterBar extends StatelessWidget {
  const _SlotFilterBar({
    required this.strings,
    required this.snapshot,
    required this.selectedSlot,
    required this.currentTimeSlot,
    required this.onSelectSlot,
  });

  final AppStrings strings;
  final TodayScheduleSnapshot snapshot;
  final DoseSlot? selectedSlot;
  final DoseSlot currentTimeSlot;
  final ValueChanged<DoseSlot?> onSelectSlot;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SlotFilterPill(
            label: strings.allSlots,
            countLabel: '${snapshot.totalDoses}',
            icon: Icons.view_agenda_outlined,
            accentColor: Theme.of(context).colorScheme.primary,
            selected: selectedSlot == null,
            onTap: () => onSelectSlot(null),
          ),
        ),
        const SizedBox(width: 6),
        for (var i = 0; i < DoseSlot.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _buildSlotPill(DoseSlot.values[i]),
          ),
        ],
      ],
    );
  }

  Widget _buildSlotPill(DoseSlot slot) {
    final items = snapshot.itemsFor(slot);
    final (IconData icon, Color accent) = switch (slot) {
      DoseSlot.morning => (Icons.wb_sunny_rounded, const Color(0xFFB45309)),
      DoseSlot.afternoon => (Icons.light_mode_rounded, const Color(0xFF0369A1)),
      DoseSlot.night => (Icons.nights_stay_rounded, const Color(0xFF4338CA)),
    };

    return _SlotFilterPill(
      label: strings.slotName(slot),
      countLabel: '${items.length}',
      icon: icon,
      accentColor: accent,
      selected: selectedSlot == slot,
      showDot: slot == currentTimeSlot && selectedSlot != slot,
      onTap: () => onSelectSlot(slot),
    );
  }
}

class _SlotFilterPill extends StatelessWidget {
  const _SlotFilterPill({
    required this.label,
    required this.countLabel,
    required this.icon,
    required this.accentColor,
    required this.selected,
    this.showDot = false,
    required this.onTap,
  });

  final String label;
  final String countLabel;
  final IconData icon;
  final Color accentColor;
  final bool selected;
  final bool showDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accentColor : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? accentColor
                  : showDot
                  ? accentColor.withValues(alpha: 0.5)
                  : AppTheme.cardBorder,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: selected ? Colors.white : accentColor,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    countLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : accentColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddProfileDialog extends StatefulWidget {
  const _AddProfileDialog({required this.strings});

  final AppStrings strings;

  @override
  State<_AddProfileDialog> createState() => _AddProfileDialogState();
}

class _AddProfileDialogState extends State<_AddProfileDialog> {
  static const _quickRelations = ['Father', 'Mother', 'Spouse', 'Child', 'Other'];

  late final TextEditingController _nameController;
  late final TextEditingController _relationController;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _relationController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _relationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(s.addFamilyProfile),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: s.nameLabel,
                hintText: s.nameHint,
                errorText: _validationError,
              ),
              onChanged: (_) {
                if (_validationError != null) {
                  setState(() => _validationError = null);
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _relationController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: s.relationLabel,
                hintText: s.relationHint,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final rel in _quickRelations)
                  ActionChip(
                    label: Text(rel),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _relationController.text = rel;
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final relation = _relationController.text.trim();
            if (name.isEmpty) {
              setState(() => _validationError = s.pleaseEnterName);
              return;
            }
            Navigator.of(context).pop((
              name: name,
              relation: relation.isEmpty ? 'Family' : relation,
            ));
          },
          child: Text(s.addButton),
        ),
      ],
    );
  }
}

class _EditMedicineDialog extends StatefulWidget {
  const _EditMedicineDialog({
    required this.medicine,
    required this.onPickPillPhoto,
  });

  final Medicine medicine;
  final Future<String?> Function(ImageSource source) onPickPillPhoto;

  @override
  State<_EditMedicineDialog> createState() => _EditMedicineDialogState();
}

class _EditMedicineDialogState extends State<_EditMedicineDialog> {
  late final TextEditingController _stockController;
  late final TextEditingController _thresholdController;
  String? _currentPillPath;
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _stockController = TextEditingController(
      text: widget.medicine.stockCount == 0
          ? ''
          : widget.medicine.stockCount.toString(),
    );
    _thresholdController = TextEditingController(
      text: widget.medicine.lowStockThreshold.toString(),
    );
    _currentPillPath = widget.medicine.pillImagePath;
  }

  @override
  void dispose() {
    _stockController.dispose();
    _thresholdController.dispose();
    super.dispose();
  }

  Future<void> _pickPillPhoto(ImageSource source) async {
    try {
      final savedPath = await widget.onPickPillPhoto(source);
      if (savedPath != null && mounted) {
        setState(() {
          _currentPillPath = savedPath;
          _photoError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _photoError = 'Could not attach photo: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pillPath = _currentPillPath;
    final hasPillImage =
        pillPath != null &&
        pillPath.isNotEmpty &&
        File(pillPath).existsSync();

    return AlertDialog(
      title: Text(widget.medicine.name),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _stockController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Total Tablets/Units Left',
                hintText: '0 = untracked',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _thresholdController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Low Stock Alert Threshold',
                hintText: 'Default: 3',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Pill / Strip Photo',
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (hasPillImage)
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(pillPath),
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 56,
                        height: 56,
                        color: const Color(0xFFE2E8F0),
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: [
                        TextButton(
                          onPressed: () => _pickPillPhoto(ImageSource.camera),
                          child: const Text('Camera'),
                        ),
                        TextButton(
                          onPressed: () => _pickPillPhoto(ImageSource.gallery),
                          child: const Text('Gallery'),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _currentPillPath = null),
                          child: const Text('Remove'),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickPillPhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Camera'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickPillPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Gallery'),
                    ),
                  ),
                ],
              ),
            if (_photoError != null) ...[
              const SizedBox(height: 8),
              Text(
                _photoError!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final parsedStock = int.tryParse(_stockController.text.trim()) ?? 0;
            final parsedThreshold =
                int.tryParse(_thresholdController.text.trim()) ??
                ReminderDefaults.defaultLowStockThreshold;
            Navigator.of(context).pop(
              widget.medicine.copyWith(
                stockCount: parsedStock < 0 ? 0 : parsedStock,
                lowStockThreshold: parsedThreshold < 1
                    ? ReminderDefaults.defaultLowStockThreshold
                    : parsedThreshold,
                pillImagePath: _currentPillPath,
                clearPillImagePath: _currentPillPath == null,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ReminderTimesDialog extends StatefulWidget {
  const _ReminderTimesDialog({required this.profile});

  final Profile profile;

  @override
  State<_ReminderTimesDialog> createState() => _ReminderTimesDialogState();
}

class _ReminderTimesDialogState extends State<_ReminderTimesDialog> {
  late int _morningHour;
  late int _morningMinute;
  late int _afternoonHour;
  late int _afternoonMinute;
  late int _nightHour;
  late int _nightMinute;
  bool _applyToExisting = true;

  @override
  void initState() {
    super.initState();
    _morningHour = widget.profile.morningHour;
    _morningMinute = widget.profile.morningMinute;
    _afternoonHour = widget.profile.afternoonHour;
    _afternoonMinute = widget.profile.afternoonMinute;
    _nightHour = widget.profile.nightHour;
    _nightMinute = widget.profile.nightMinute;
  }

  Future<void> _pickTimeFor(DoseSlot slot) async {
    final (hour, minute) = switch (slot) {
      DoseSlot.morning => (_morningHour, _morningMinute),
      DoseSlot.afternoon => (_afternoonHour, _afternoonMinute),
      DoseSlot.night => (_nightHour, _nightMinute),
    };

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
      helpText: '${slot.label} (${slot.banglaLabel}) reminder time',
    );
    if (picked == null || !mounted) return;

    setState(() {
      switch (slot) {
        case DoseSlot.morning:
          _morningHour = picked.hour;
          _morningMinute = picked.minute;
        case DoseSlot.afternoon:
          _afternoonHour = picked.hour;
          _afternoonMinute = picked.minute;
        case DoseSlot.night:
          _nightHour = picked.hour;
          _nightMinute = picked.minute;
      }
    });
  }

  void _resetDefaults() {
    setState(() {
      _morningHour = ReminderDefaults.morningHour;
      _morningMinute = ReminderDefaults.morningMinute;
      _afternoonHour = ReminderDefaults.afternoonHour;
      _afternoonMinute = ReminderDefaults.afternoonMinute;
      _nightHour = ReminderDefaults.nightHour;
      _nightMinute = ReminderDefaults.nightMinute;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Reminder Times'),
          Text(
            'Profile: ${widget.profile.name}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SlotTimeRow(
              icon: Icons.wb_sunny_outlined,
              iconColor: const Color(0xFFB45309),
              title: 'Morning (সকাল)',
              timeLabel: ReminderDefaults.formatTimeOfDay(
                _morningHour,
                _morningMinute,
              ),
              onTap: () => _pickTimeFor(DoseSlot.morning),
            ),
            const SizedBox(height: 8),
            _SlotTimeRow(
              icon: Icons.light_mode_outlined,
              iconColor: const Color(0xFF0369A1),
              title: 'Afternoon (দুপুর)',
              timeLabel: ReminderDefaults.formatTimeOfDay(
                _afternoonHour,
                _afternoonMinute,
              ),
              onTap: () => _pickTimeFor(DoseSlot.afternoon),
            ),
            const SizedBox(height: 8),
            _SlotTimeRow(
              icon: Icons.nights_stay_outlined,
              iconColor: const Color(0xFF5B21B6),
              title: 'Night (রাত)',
              timeLabel: ReminderDefaults.formatTimeOfDay(
                _nightHour,
                _nightMinute,
              ),
              onTap: () => _pickTimeFor(DoseSlot.night),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _applyToExisting,
              onChanged: (value) {
                setState(() => _applyToExisting = value ?? true);
              },
              title: const Text(
                'Update existing active reminders',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _resetDefaults,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Reset to defaults (8:30 AM / 2:00 PM / 9:30 PM)'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            morningHour: _morningHour,
            morningMinute: _morningMinute,
            afternoonHour: _afternoonHour,
            afternoonMinute: _afternoonMinute,
            nightHour: _nightHour,
            nightMinute: _nightMinute,
            applyToExisting: _applyToExisting,
          )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _SlotTimeRow extends StatelessWidget {
  const _SlotTimeRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.timeLabel,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String timeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.cardBorder),
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  timeLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
