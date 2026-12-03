import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/today_dose_item.dart';

/// Single medicine row inside a Morning / Afternoon / Night reminder section
/// with immediate Taken and Skipped toggles.
class DoseItemTile extends StatelessWidget {
  const DoseItemTile({
    super.key,
    required this.item,
    required this.onToggleTaken,
    required this.onToggleSkipped,
    required this.onStopMedicine,
  });

  final TodayDoseItem item;
  final VoidCallback onToggleTaken;
  final VoidCallback onToggleSkipped;
  final VoidCallback onStopMedicine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTaken = item.status == DoseStatus.taken;
    final isSkipped = item.status == DoseStatus.skipped;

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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.medicine.name,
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
                        _MetaPill(
                          icon: Icons.restaurant_outlined,
                          label:
                              '${item.medicine.mealRelation.label} (${item.medicine.mealRelation.banglaLabel})',
                        ),
                        _MetaPill(
                          icon: Icons.calendar_today_outlined,
                          label: item.durationLabel,
                        ),
                      ],
                    ),
                    if (item.medicine.notes.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.medicine.notes,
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
                  if (value == 'stop') {
                    onStopMedicine();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem<String>(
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
