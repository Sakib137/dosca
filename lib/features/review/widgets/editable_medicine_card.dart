import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/constants/reminder_defaults.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/settings_service.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/extracted_medicine.dart';
import '../../../data/models/meal_relation.dart';
import '../../../data/models/profile.dart';

/// Editable medicine card on the Review & Confirm safety gate.
/// Highlights its border in amber/yellow whenever `confidence == "low"`.
class EditableMedicineCard extends StatefulWidget {
  const EditableMedicineCard({
    super.key,
    required this.index,
    required this.medicine,
    required this.activeProfile,
    this.settings = const AppSettings(),
    this.strings = const AppStrings('en'),
    required this.onNameChanged,
    this.onBanglaNameChanged,
    this.onPreviewBanglaVoice,
    required this.onToggleSlot,
    required this.onSlotTimeChanged,
    required this.onMealRelationChanged,
    required this.onDurationChanged,
    required this.onStockCountChanged,
    required this.onNotesChanged,
    required this.onAttachPillImage,
    required this.onRemovePillImage,
    required this.onRemove,
    this.onPreviewPillImage,
  });

  final int index;
  final ExtractedMedicine medicine;
  final Profile activeProfile;
  final AppSettings settings;
  final AppStrings strings;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String>? onBanglaNameChanged;
  final ValueChanged<String>? onPreviewBanglaVoice;
  final ValueChanged<DoseSlot> onToggleSlot;
  final void Function(DoseSlot slot, int hour, int minute) onSlotTimeChanged;
  final ValueChanged<MealRelation> onMealRelationChanged;
  final ValueChanged<int> onDurationChanged;
  final ValueChanged<int> onStockCountChanged;
  final ValueChanged<String> onNotesChanged;
  final Future<void> Function(ImageSource source) onAttachPillImage;
  final VoidCallback onRemovePillImage;
  final VoidCallback onRemove;
  final ValueChanged<String>? onPreviewPillImage;

  @override
  State<EditableMedicineCard> createState() => _EditableMedicineCardState();
}

class _EditableMedicineCardState extends State<EditableMedicineCard> {
  late final TextEditingController _nameController;
  late final TextEditingController _banglaNameController;
  late final TextEditingController _durationController;
  late final TextEditingController _stockController;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.medicine.name);
    _banglaNameController = TextEditingController(
      text: widget.medicine.banglaName,
    );
    _durationController = TextEditingController(
      text: widget.medicine.durationDays == 0
          ? ''
          : widget.medicine.durationDays.toString(),
    );
    _stockController = TextEditingController(
      text: widget.medicine.stockCount == 0
          ? ''
          : widget.medicine.stockCount.toString(),
    );
    _notesController = TextEditingController(text: widget.medicine.notes);
  }

  @override
  void didUpdateWidget(covariant EditableMedicineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final expectedDurationText = widget.medicine.durationDays == 0
        ? ''
        : widget.medicine.durationDays.toString();
    if (oldWidget.medicine.durationDays != widget.medicine.durationDays &&
        _durationController.text != expectedDurationText) {
      _durationController.text = expectedDurationText;
    }

    final expectedStockText = widget.medicine.stockCount == 0
        ? ''
        : widget.medicine.stockCount.toString();
    if (oldWidget.medicine.stockCount != widget.medicine.stockCount &&
        _stockController.text != expectedStockText) {
      _stockController.text = expectedStockText;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _banglaNameController.dispose();
    _durationController.dispose();
    _stockController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  ({int hour, int minute}) _effectiveTimeFor(DoseSlot slot) {
    return widget.medicine.customSlotTimes[slot] ??
        widget.settings.effectiveAlarmTime(
          slot: slot,
          mealRelation: widget.medicine.mealRelation,
          baseOverride: widget.activeProfile.timeForSlot(slot),
        );
  }

  Future<void> _pickSlotTime(DoseSlot slot) async {
    final current = _effectiveTimeFor(slot);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      helpText: '${widget.strings.slotName(slot)} — ${widget.strings.reminderTimes}',
    );
    if (picked != null) {
      widget.onSlotTimeChanged(slot, picked.hour, picked.minute);
    }
  }

  Future<void> _showPhotoSourceSheet() async {
    final s = widget.strings;
    final selectedSource = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: Text(s.takePhotoCamera),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(s.chooseFromGallery),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (selectedSource != null) {
      await widget.onAttachPillImage(selectedSource);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.strings;
    final med = widget.medicine;
    final isLowConfidence = med.isLowConfidence;
    final pillPath = med.pillImagePath;
    final hasPillImage =
        pillPath != null &&
        pillPath.isNotEmpty &&
        File(pillPath).existsSync();

    return Card(
      color: isLowConfidence ? AppTheme.lowConfidenceSurface : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isLowConfidence
              ? AppTheme.lowConfidenceBorder
              : AppTheme.cardBorder,
          width: isLowConfidence ? 2.2 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card header: index + confidence indicator + delete button
            Row(
              children: [
                Text(
                  s.medicineNumber(widget.index),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                if (isLowConfidence)
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppTheme.lowConfidenceBorder,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: Color(0xFFB45309),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              s.lowConfidenceDoubleCheck,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF92400E),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  const Spacer(),
                IconButton(
                  onPressed: widget.onRemove,
                  tooltip: s.remove,
                  icon: const Icon(Icons.delete_outline, size: 20),
                  color: theme.colorScheme.error,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 1. Medicine Name
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: s.medicineNameLabel,
                hintText: s.medicineNameHint,
              ),
              onChanged: widget.onNameChanged,
            ),
            const SizedBox(height: 10),

            // 1b. Phonetic Bangla Pronunciation for natural Bangla TTS
            TextField(
              controller: _banglaNameController,
              decoration: InputDecoration(
                labelText: s.banglaPronunciationLabel,
                hintText: s.banglaPronunciationHint,
                suffixIcon: widget.onPreviewBanglaVoice == null
                    ? null
                    : IconButton(
                        tooltip: s.speakReminderTooltip,
                        icon: const Icon(Icons.volume_up_outlined, size: 20),
                        onPressed: () {
                          final sample = _banglaNameController.text.trim();
                          final fallback = _nameController.text.trim();
                          final spoken = sample.isNotEmpty ? sample : fallback;
                          if (spoken.isNotEmpty) {
                            widget.onPreviewBanglaVoice!(spoken);
                          }
                        },
                      ),
              ),
              onChanged: widget.onBanglaNameChanged,
            ),
            const SizedBox(height: 14),

            // 2. Dosage Pattern (1+0+1 toggles for Morning / Afternoon / Night)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  s.dosagePattern,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: med.hasAtLeastOneDose
                        ? theme.colorScheme.primaryContainer
                        : const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    med.dosagePattern,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: med.hasAtLeastOneDose
                          ? theme.colorScheme.onPrimaryContainer
                          : const Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _DoseSlotToggle(
                    slotLabel: s.slotName(DoseSlot.morning),
                    setTimeLabel: s.setTime,
                    selected: med.morning == 1,
                    timeLabel: ReminderDefaults.formatTimeOfDay(
                      _effectiveTimeFor(DoseSlot.morning).hour,
                      _effectiveTimeFor(DoseSlot.morning).minute,
                    ),
                    onTap: () => widget.onToggleSlot(DoseSlot.morning),
                    onEditTime: () => _pickSlotTime(DoseSlot.morning),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DoseSlotToggle(
                    slotLabel: s.slotName(DoseSlot.afternoon),
                    setTimeLabel: s.setTime,
                    selected: med.afternoon == 1,
                    timeLabel: ReminderDefaults.formatTimeOfDay(
                      _effectiveTimeFor(DoseSlot.afternoon).hour,
                      _effectiveTimeFor(DoseSlot.afternoon).minute,
                    ),
                    onTap: () => widget.onToggleSlot(DoseSlot.afternoon),
                    onEditTime: () => _pickSlotTime(DoseSlot.afternoon),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DoseSlotToggle(
                    slotLabel: s.slotName(DoseSlot.night),
                    setTimeLabel: s.setTime,
                    selected: med.night == 1,
                    timeLabel: ReminderDefaults.formatTimeOfDay(
                      _effectiveTimeFor(DoseSlot.night).hour,
                      _effectiveTimeFor(DoseSlot.night).minute,
                    ),
                    onTap: () => widget.onToggleSlot(DoseSlot.night),
                    onEditTime: () => _pickSlotTime(DoseSlot.night),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 3. Meal Timing (Before Meal / After Meal / Anytime)
            Text(
              s.mealTiming,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final relation in MealRelation.values)
                  ChoiceChip(
                    label: Text(s.mealRelationLabel(relation)),
                    selected: med.mealRelation == relation,
                    onSelected: (_) => widget.onMealRelationChanged(relation),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // 4. Duration (days) + Ongoing (চলবে) preset
            Text(
              s.durationDays,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 112,
                  child: TextField(
                    controller: _durationController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      hintText: s.ongoing,
                      suffixText: 'd',
                    ),
                    onChanged: (value) {
                      final parsed = int.tryParse(value.trim()) ?? 0;
                      widget.onDurationChanged(parsed);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _DurationChip(
                        label: '7d',
                        selected: med.durationDays == 7,
                        onTap: () => widget.onDurationChanged(7),
                      ),
                      _DurationChip(
                        label: '14d',
                        selected: med.durationDays == 14,
                        onTap: () => widget.onDurationChanged(14),
                      ),
                      _DurationChip(
                        label: '30d',
                        selected: med.durationDays == 30,
                        onTap: () => widget.onDurationChanged(30),
                      ),
                      _DurationChip(
                        label: 'চলবে',
                        selected: med.durationDays == 0,
                        onTap: () => widget.onDurationChanged(0),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 5. Optional Stock Count for Refill Tracking
            TextField(
              controller: _stockController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: s.totalTabletsBought,
                hintText: s.totalTabletsHint,
                prefixIcon: const Icon(Icons.inventory_2_outlined, size: 20),
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value.trim()) ?? 0;
                widget.onStockCountChanged(parsed);
              },
            ),
            const SizedBox(height: 12),

            // 6. Optional Pill / Strip Photo Attachment
            if (hasPillImage)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.cardBorder),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: widget.onPreviewPillImage == null
                          ? null
                          : () => widget.onPreviewPillImage!(pillPath),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(pillPath),
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 48,
                            height: 48,
                            color: const Color(0xFFE2E8F0),
                            child: const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.pillPhotoAttached,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            s.tapPhotoToPreview,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _showPhotoSourceSheet,
                      child: Text(s.change),
                    ),
                    IconButton(
                      onPressed: widget.onRemovePillImage,
                      tooltip: s.remove,
                      icon: const Icon(Icons.close, size: 18),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: _showPhotoSourceSheet,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: Text(s.attachPillPhoto),
              ),
            const SizedBox(height: 12),

            // 7. Optional Doctor Notes
            TextField(
              controller: _notesController,
              decoration: InputDecoration(
                labelText: s.notesOptional,
                hintText: s.notesHint,
              ),
              onChanged: widget.onNotesChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _DoseSlotToggle extends StatelessWidget {
  const _DoseSlotToggle({
    required this.slotLabel,
    required this.setTimeLabel,
    required this.selected,
    required this.timeLabel,
    required this.onTap,
    required this.onEditTime,
  });

  final String slotLabel;
  final String setTimeLabel;
  final bool selected;
  final String timeLabel;
  final VoidCallback onTap;
  final VoidCallback onEditTime;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: selected ? colorScheme.primary : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? colorScheme.primary : AppTheme.cardBorder,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    slotLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    selected ? '1 • $timeLabel' : '0 • Off',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: selected
                          ? Colors.white.withValues(alpha: 0.9)
                          : const Color(0xFF64748B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (selected) ...[
          const SizedBox(height: 4),
          InkWell(
            onTap: onEditTime,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.schedule, size: 12, color: colorScheme.primary),
                  const SizedBox(width: 3),
                  Text(
                    setTimeLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DurationChip extends StatelessWidget {
  const _DurationChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }
}
