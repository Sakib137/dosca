import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../data/models/dose_slot.dart';
import '../view_models/review_confirm_view_model.dart';
import '../widgets/editable_medicine_card.dart';

/// Screen 2: Review & Confirm Screen (Safety Gate).
/// Displays editable cards for all extracted medicines, highlights low-confidence
/// entries in amber/yellow, displays the mandatory safety disclaimer banner,
/// and saves + schedules daily local notifications under the active family profile.
class ReviewConfirmScreen extends ConsumerWidget {
  const ReviewConfirmScreen({super.key});

  static const String safetyDisclaimer =
      'Please verify all doses against your original prescription before saving.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(reviewConfirmViewModelProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(appStringsProvider);
    final viewModel = ref.read(reviewConfirmViewModelProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(state.isManualEntry ? s.addMedicineTitle : s.reviewAndConfirm),
            Text(
              s.profileLabel(activeProfile.name, activeProfile.relation),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          if (state.croppedImagePath != null)
            TextButton.icon(
              onPressed: () =>
                  _showImagePreview(context, state.croppedImagePath!),
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(s.viewRx),
            ),
        ],
      ),
      body: Column(
        children: [
          // Mandatory safety disclaimer banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(
              color: AppTheme.lowConfidenceSurface,
              border: Border(
                bottom: BorderSide(color: Color(0xFFFDE68A)),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.health_and_safety_outlined,
                  size: 20,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.safetyDisclaimer,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (state.errorMessage != null)
            Container(
              width: double.infinity,
              color: const Color(0xFFFEF2F2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Color(0xFF991B1B),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.errorMessage!,
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                Row(
                  children: [
                    Text(
                      state.isManualEntry
                          ? s.medicinesToAdd(state.medicines.length)
                          : s.medicinesDetected(state.medicines.length),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (state.lowConfidenceCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          s.needReviewCount(state.lowConfidenceCount),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),

                if (state.medicines.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(
                            'No medicines in this list.',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Add a medicine manually below or go back to re-crop the prescription.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < state.medicines.length; i++) ...[
                    EditableMedicineCard(
                      key: ValueKey(state.medicines[i].localId),
                      index: i,
                      medicine: state.medicines[i],
                      activeProfile: activeProfile,
                      settings: settings,
                      strings: s,
                      onNameChanged: (val) => viewModel.updateName(
                        state.medicines[i].localId,
                        val,
                      ),
                      onBanglaNameChanged: (val) => viewModel.updateBanglaName(
                        state.medicines[i].localId,
                        val,
                      ),
                      onPreviewBanglaVoice: (text) {
                        ref
                            .read(voiceSpeakerProvider)
                            .speak(text, languageCode: 'bn');
                      },
                      onToggleSlot: (slot) => viewModel.toggleSlot(
                        state.medicines[i].localId,
                        slot,
                      ),
                      onSlotTimeChanged: (slot, hour, minute) =>
                          viewModel.updateSlotTime(
                            state.medicines[i].localId,
                            slot,
                            hour: hour,
                            minute: minute,
                          ),
                      onMealRelationChanged: (relation) =>
                          viewModel.updateMealRelation(
                            state.medicines[i].localId,
                            relation,
                          ),
                      onDurationChanged: (days) => viewModel.updateDurationDays(
                        state.medicines[i].localId,
                        days,
                      ),
                      onStockCountChanged: (stock) =>
                          viewModel.updateStockCount(
                            state.medicines[i].localId,
                            stock,
                          ),
                      onNotesChanged: (notes) => viewModel.updateNotes(
                        state.medicines[i].localId,
                        notes,
                      ),
                      onAttachPillImage: (source) => viewModel.attachPillImage(
                        state.medicines[i].localId,
                        source,
                      ),
                      onRemovePillImage: () => viewModel.setPillImagePath(
                        state.medicines[i].localId,
                        null,
                      ),
                      onPreviewPillImage: (path) =>
                          _showImagePreview(context, path),
                      onRemove: () => viewModel.removeMedicine(
                        state.medicines[i].localId,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                OutlinedButton.icon(
                  onPressed: state.isSaving ? null : viewModel.addBlankMedicine,
                  icon: const Icon(Icons.add),
                  label: Text(s.addMissingMedicine),
                ),
              ],
            ),
          ),

          // Sticky bottom confirmation bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.cardBorder)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${s.slotName(DoseSlot.morning)} ${activeProfile.formattedTimeForSlot(DoseSlot.morning)} • ${s.slotName(DoseSlot.afternoon)} ${activeProfile.formattedTimeForSlot(DoseSlot.afternoon)} • ${s.slotName(DoseSlot.night)} ${activeProfile.formattedTimeForSlot(DoseSlot.night)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: state.isSaving
                        ? null
                        : () => _handleSave(context, ref),
                    icon: state.isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.notifications_active_outlined),
                    label: Text(
                      state.isSaving ? s.saving : s.saveAndSchedule,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSave(BuildContext context, WidgetRef ref) async {
    final activeProfile = ref.read(activeProfileProvider);
    final savedCount = await ref
        .read(reviewConfirmViewModelProvider.notifier)
        .saveAndSchedule();

    if (savedCount == null || !context.mounted) return;

    final s = ref.read(appStringsProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(s.savedForProfile(savedCount, activeProfile.name)),
      ),
    );

    // Return directly to Screen 3 (Home: Today's Reminders).
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _showImagePreview(BuildContext context, String imagePath) {
    final file = File(imagePath);
    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Image file could not be found.')),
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
}
