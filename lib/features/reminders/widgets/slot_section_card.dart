import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../data/models/dose_log.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/today_dose_item.dart';
import 'dose_item_tile.dart';

/// Distinct, color-coded Morning / Afternoon / Night section without heavy
/// nested card-inside-card borders so each time of day stands out immediately.
class SlotSectionCard extends StatelessWidget {
  const SlotSectionCard({
    super.key,
    required this.slot,
    required this.items,
    this.strings = const AppStrings('en'),
    this.isCurrentTimeSlot = false,
    required this.onToggleStatus,
    required this.onStopMedicine,
    this.slotTimeLabel,
    this.onEditSlotTime,
    this.onEditDoseTime,
    this.onPreviewPillImage,
    this.onEditMedicine,
    this.onSpeakDose,
  });

  final DoseSlot slot;
  final List<TodayDoseItem> items;
  final AppStrings strings;
  final bool isCurrentTimeSlot;
  final void Function(TodayDoseItem item, DoseStatus targetStatus)
  onToggleStatus;
  final void Function(TodayDoseItem item) onStopMedicine;
  final String? slotTimeLabel;
  final VoidCallback? onEditSlotTime;
  final void Function(TodayDoseItem item)? onEditDoseTime;
  final ValueChanged<String>? onPreviewPillImage;
  final void Function(TodayDoseItem item)? onEditMedicine;
  final void Function(TodayDoseItem item)? onSpeakDose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final takenCount = items
        .where((item) => item.status == DoseStatus.taken)
        .length;

    final (IconData icon, Color headerBg, Color headerBorder, Color accentFg) =
        switch (slot) {
          DoseSlot.morning => (
            Icons.wb_sunny_rounded,
            const Color(0xFFFFFBEB),
            const Color(0xFFFDE68A),
            const Color(0xFFB45309),
          ),
          DoseSlot.afternoon => (
            Icons.light_mode_rounded,
            const Color(0xFFF0F9FF),
            const Color(0xFFBAE6FD),
            const Color(0xFF0369A1),
          ),
          DoseSlot.night => (
            Icons.nights_stay_rounded,
            const Color(0xFFEEF2FF),
            const Color(0xFFC7D2FE),
            const Color(0xFF4338CA),
          ),
        };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Distinct color-coded section header band
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: headerBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isCurrentTimeSlot ? accentFg : headerBorder,
              width: isCurrentTimeSlot ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: accentFg, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            strings.slotHeader(slot),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: accentFg,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isCurrentTimeSlot) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accentFg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              strings.nowBadge,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    InkWell(
                      onTap: onEditSlotTime,
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            slotTimeLabel ?? slot.formattedDefaultTime,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: accentFg.withValues(alpha: 0.85),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (onEditSlotTime != null) ...[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.edit_outlined,
                              size: 12,
                              color: accentFg.withValues(alpha: 0.85),
                            ),
                          ],
                        ],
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
                        : Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    strings.takenRatio(takenCount, items.length),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: takenCount == items.length
                          ? const Color(0xFF166534)
                          : accentFg,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Text(
              strings.noMedicinesForSlot(slot),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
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
                strings: strings,
                onToggleTaken: () => onToggleStatus(item, DoseStatus.taken),
                onToggleSkipped: () => onToggleStatus(item, DoseStatus.skipped),
                onStopMedicine: () => onStopMedicine(item),
                onPreviewPillImage: onPreviewPillImage,
                onEditMedicine: onEditMedicine == null
                    ? null
                    : () => onEditMedicine!(item),
                onEditTime: onEditDoseTime == null
                    ? null
                    : () => onEditDoseTime!(item),
                onSpeakDose: onSpeakDose == null
                    ? null
                    : () => onSpeakDose!(item),
              );
            },
          ),
      ],
    );
  }
}
