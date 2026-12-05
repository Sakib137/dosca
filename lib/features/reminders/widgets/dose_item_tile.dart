import 'dart:io';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/today_dose_item.dart';

/// Single medicine row inside a Morning / Afternoon / Night reminder section
/// with optional pill strip thumbnail preview, low-stock alert badge,
/// and immediate Taken / Skipped toggles.
class DoseItemTile extends StatelessWidget {
  const DoseItemTile({
    super.key,
    required this.item,
    required this.onToggleTaken,
    required this.onToggleSkipped,
    required this.onStopMedicine,
    this.onPreviewPillImage,
    this.onEditMedicine,
    this.onEditTime,
  });

  final TodayDoseItem item;
  final VoidCallback onToggleTaken;
  final VoidCallback onToggleSkipped;
  final VoidCallback onStopMedicine;
  final ValueChanged<String>? onPreviewPillImage;
  final VoidCallback? onEditMedicine;
  final VoidCallback? onEditTime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final med = item.medicine;
    final isTaken = item.status == DoseStatus.taken;
    final isSkipped = item.status == DoseStatus.skipped;

    final pillPath = med.pillImagePath;
    final hasPillImage =
        pillPath != null &&
        pillPath.isNotEmpty &&
        File(pillPath).existsSync();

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

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                    Text(
                      med.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        decoration: isTaken ? TextDecoration.lineThrough : null,
                        color: isSkipped
                            ? theme.colorScheme.onSurfaceVariant
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _TimePill(
                          label: item.formattedTime,
                          onTap: onEditTime,
                        ),
                        _MetaPill(
                          icon: Icons.restaurant_outlined,
                          label:
                              '${med.mealRelation.label} (${med.mealRelation.banglaLabel})',
                        ),
                        _MetaPill(
                          icon: Icons.calendar_today_outlined,
                          label: item.durationLabel,
                        ),
                        if (med.isLowStock)
                          _LowStockBadge(remainingCount: med.stockCount)
                        else if (med.isStockTracked)
                          _MetaPill(
                            icon: Icons.inventory_2_outlined,
                            label: '${med.stockCount} left',
                          ),
                      ],
                    ),
                    if (med.notes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        med.notes,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Medicine options',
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
                    const PopupMenuItem<String>(
                      value: 'time',
                      child: Row(
                        children: [
                          Icon(Icons.schedule_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('Change reminder time'),
                        ],
                      ),
                    ),
                  if (onEditMedicine != null)
                    const PopupMenuItem<String>(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 8),
                          Text('Edit photo & stock'),
                        ],
                      ),
                    ),
                  const PopupMenuItem<String>(
                    value: 'stop',
                    child: Row(
                      children: [
                        Icon(
                          Icons.notifications_off_outlined,
                          size: 18,
                          color: Colors.red,
                        ),
                        SizedBox(width: 8),
                        Text('Stop reminder'),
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatusToggleButton(
                  label: 'Taken',
                  icon: isTaken
                      ? Icons.check_circle
                      : Icons.check_circle_outline,
                  selected: isTaken,
                  activeColor: AppTheme.takenGreen,
                  onPressed: onToggleTaken,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatusToggleButton(
                  label: 'Skipped',
                  icon: isSkipped ? Icons.cancel : Icons.cancel_outlined,
                  selected: isSkipped,
                  activeColor: AppTheme.skippedSlate,
                  onPressed: onToggleSkipped,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Material(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule, size: 13, color: primary),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 3),
                Icon(Icons.edit_outlined, size: 11, color: primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LowStockBadge extends StatelessWidget {
  const _LowStockBadge({required this.remainingCount});

  final int remainingCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
            'Low Stock ($remainingCount left)',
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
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
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? activeColor : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? activeColor : AppTheme.cardBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : const Color(0xFF475569),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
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
