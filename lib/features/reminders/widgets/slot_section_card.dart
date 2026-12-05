import 'package:flutter/material.dart';

import '../../../data/models/dose_log.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/today_dose_item.dart';
import 'dose_item_tile.dart';

/// Groups today's medicines under a Morning, Afternoon, or Night time block.
class SlotSectionCard extends StatelessWidget {
  const SlotSectionCard({
    super.key,
    required this.slot,
    required this.items,
    required this.onToggleStatus,
    required this.onStopMedicine,
    this.slotTimeLabel,
    this.onEditSlotTime,
    this.onEditDoseTime,
    this.onPreviewPillImage,
    this.onEditMedicine,
  });

  final DoseSlot slot;
  final List<TodayDoseItem> items;
  final void Function(TodayDoseItem item, DoseStatus targetStatus)
  onToggleStatus;
  final void Function(TodayDoseItem item) onStopMedicine;
  final String? slotTimeLabel;
  final VoidCallback? onEditSlotTime;
  final void Function(TodayDoseItem item)? onEditDoseTime;
  final ValueChanged<String>? onPreviewPillImage;
  final void Function(TodayDoseItem item)? onEditMedicine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final takenCount = items
        .where((item) => item.status == DoseStatus.taken)
        .length;

    final (IconData icon, Color accentBg, Color accentFg) = switch (slot) {
      DoseSlot.morning => (
        Icons.wb_sunny_outlined,
        const Color(0xFFFEF3C7),
        const Color(0xFFB45309),
      ),
      DoseSlot.afternoon => (
        Icons.light_mode_outlined,
        const Color(0xFFE0F2FE),
        const Color(0xFF0369A1),
      ),
      DoseSlot.night => (
        Icons.nights_stay_outlined,
        const Color(0xFFEDE9FE),
        const Color(0xFF5B21B6),
      ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accentBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accentFg, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${slot.label} (${slot.banglaLabel})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      InkWell(
                        onTap: onEditSlotTime,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                slotTimeLabel ?? slot.formattedDefaultTime,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: onEditSlotTime != null
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                  fontWeight: onEditSlotTime != null
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                              if (onEditSlotTime != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 13,
                                  color: theme.colorScheme.primary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: takenCount == items.length
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$takenCount/${items.length} taken',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: takenCount == items.length
                            ? const Color(0xFF166534)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No medicines scheduled for ${slot.label.toLowerCase()}.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return DoseItemTile(
                    item: item,
                    onToggleTaken: () =>
                        onToggleStatus(item, DoseStatus.taken),
                    onToggleSkipped: () =>
                        onToggleStatus(item, DoseStatus.skipped),
                    onStopMedicine: () => onStopMedicine(item),
                    onPreviewPillImage: onPreviewPillImage,
                    onEditMedicine: onEditMedicine == null
                        ? null
                        : () => onEditMedicine!(item),
                    onEditTime: onEditDoseTime == null
                        ? null
                        : () => onEditDoseTime!(item),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
