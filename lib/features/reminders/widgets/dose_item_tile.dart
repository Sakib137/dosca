import 'dart:io';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/localization/app_strings.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/today_dose_item.dart';

/// Clean, high-readability medicine card with a color-coded time-of-day accent,
/// optional 48x48 pill strip thumbnail, scannable subtitle, and clear Taken/Skipped actions.
class DoseItemTile extends StatelessWidget {
  const DoseItemTile({
    super.key,
    required this.item,
    this.strings = const AppStrings('en'),
    required this.onToggleTaken,
    required this.onToggleSkipped,
    required this.onStopMedicine,
    this.onPreviewPillImage,
    this.onEditMedicine,
    this.onEditTime,
    this.onSpeakDose,
  });

  final TodayDoseItem item;
  final AppStrings strings;
  final VoidCallback onToggleTaken;
  final VoidCallback onToggleSkipped;
  final VoidCallback onStopMedicine;
  final ValueChanged<String>? onPreviewPillImage;
  final VoidCallback? onEditMedicine;
  final VoidCallback? onEditTime;
  final VoidCallback? onSpeakDose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = strings;
    final med = item.medicine;
    final isTaken = item.status == DoseStatus.taken;
    final isSkipped = item.status == DoseStatus.skipped;

    final pillPath = med.pillImagePath;
    final hasPillImage =
        pillPath != null &&
        pillPath.isNotEmpty &&
        File(pillPath).existsSync();

    final slotAccent = switch (item.slot) {
      DoseSlot.morning => const Color(0xFFD97706),
      DoseSlot.afternoon => const Color(0xFF0284C7),
      DoseSlot.night => const Color(0xFF4F46E5),
    };

    final containerColor = switch (item.status) {
      DoseStatus.taken => const Color(0xFFF0FDF4),
      DoseStatus.skipped => const Color(0xFFF8FAFC),
      DoseStatus.pending => Colors.white,
    };

    final borderColor = switch (item.status) {
      DoseStatus.taken => const Color(0xFF86EFAC),
      DoseStatus.skipped => const Color(0xFFCBD5E1),
      DoseStatus.pending => AppTheme.cardBorder,
    };

    final durationText = s.durationRemaining(
      med.remainingDaysFrom(item.referenceDate),
    );
    final subtitleParts = <String>[
      s.mealRelationLabel(med.mealRelation),
      durationText,
      if (med.isStockTracked && !med.isLowStock) s.unitsLeft(med.stockCount),
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Thin time-of-day color strip on the left edge
            Container(
              width: 4.5,
              color: isTaken ? AppTheme.takenGreen : slotAccent,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Line 1: Optional thumbnail + Medicine name + Time chip + Options menu
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hasPillImage) ...[
                          GestureDetector(
                            onTap: onPreviewPillImage == null
                                ? null
                                : () => onPreviewPillImage!(pillPath),
                            child: Tooltip(
                              message: 'Tap to inspect pill strip',
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  File(pillPath),
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.medication_outlined,
                                      size: 22,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Text(
                                      med.name,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            decoration: isTaken
                                                ? TextDecoration.lineThrough
                                                : null,
                                            color: isSkipped
                                                ? theme
                                                      .colorScheme
                                                      .onSurfaceVariant
                                                : theme.colorScheme.onSurface,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _TimeBadge(
                                    label: item.formattedTime,
                                    accentColor: slotAccent,
                                    onTap: onEditTime,
                                  ),
                                  if (onSpeakDose != null) ...[
                                    const SizedBox(width: 4),
                                    _SpeakButton(
                                      tooltip: s.speakReminderTooltip,
                                      accentColor: slotAccent,
                                      onPressed: onSpeakDose!,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              // Line 2: Clean single-line metadata summary
                              Text(
                                subtitleParts.join(' • '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (med.isLowStock) ...[
                                const SizedBox(height: 6),
                                _LowStockBadge(
                                  label: s.lowStockBadge(med.stockCount),
                                ),
                              ],
                              if (med.notes.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  med.notes,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: s.medicineOptions,
                          padding: EdgeInsets.zero,
                          onSelected: (value) {
                            if (value == 'time') {
                              onEditTime?.call();
                            } else if (value == 'edit') {
                              onEditMedicine?.call();
                            } else if (value == 'stop') {
                              onStopMedicine();
                            }
                          },
                          itemBuilder: (context) => [
                            if (onEditTime != null)
                              PopupMenuItem<String>(
                                value: 'time',
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.schedule_outlined,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(s.changeReminderTime),
                                  ],
                                ),
                              ),
                            if (onEditMedicine != null)
                              PopupMenuItem<String>(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    const Icon(Icons.edit_outlined, size: 18),
                                    const SizedBox(width: 8),
                                    Text(s.editPhotoAndStock),
                                  ],
                                ),
                              ),
                            PopupMenuItem<String>(
                              value: 'stop',
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.notifications_off_outlined,
                                    size: 18,
                                    color: Colors.red,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(s.stopReminder),
                                ],
                              ),
                            ),
                          ],
                          icon: Icon(
                            Icons.more_vert,
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Line 3: Clear Taken (primary) vs Skipped (secondary) actions
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _StatusToggleButton(
                              label: s.taken,
                              icon: isTaken
                                  ? Icons.check_circle
                                  : Icons.check_circle_outline,
                              selected: isTaken,
                              activeColor: AppTheme.takenGreen,
                              idleBgColor: const Color(0xFFF0FDF4),
                              idleBorderColor: const Color(0xFFBBF7D0),
                              idleFgColor: const Color(0xFF166534),
                              onPressed: onToggleTaken,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: _StatusToggleButton(
                              label: s.skipped,
                              icon: isSkipped
                                  ? Icons.cancel
                                  : Icons.cancel_outlined,
                              selected: isSkipped,
                              activeColor: AppTheme.skippedSlate,
                              idleBgColor: const Color(0xFFF8FAFC),
                              idleBorderColor: AppTheme.cardBorder,
                              idleFgColor: const Color(0xFF64748B),
                              onPressed: onToggleSkipped,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeakButton extends StatelessWidget {
  const _SpeakButton({
    required this.tooltip,
    required this.accentColor,
    required this.onPressed,
  });

  final String tooltip;
  final Color accentColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: accentColor.withValues(alpha: 0.12),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.volume_up_rounded,
              size: 17,
              color: accentColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeBadge extends StatelessWidget {
  const _TimeBadge({
    required this.label,
    required this.accentColor,
    this.onTap,
  });

  final String label;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accentColor.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule, size: 13, color: accentColor),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LowStockBadge extends StatelessWidget {
  const _LowStockBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.lowConfidenceBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 13,
            color: Color(0xFFB45309),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusToggleButton extends StatelessWidget {
  const _StatusToggleButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.idleBgColor,
    required this.idleBorderColor,
    required this.idleFgColor,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final Color idleBgColor;
  final Color idleBorderColor;
  final Color idleFgColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? activeColor : idleBgColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? activeColor : idleBorderColor,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? Colors.white : idleFgColor,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : idleFgColor,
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
