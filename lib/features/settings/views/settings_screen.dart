import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/services/backup_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/voice_reminder_service.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/profile.dart';
import '../../reminders/view_models/today_reminders_view_model.dart';

/// Offline Settings screen for language toggle (`English` / `বাংলা`),
/// customizable alarm times + before-meal offset, and 1-tap JSON backup/restore.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isUpdatingAlarms = false;
  bool _isExportingBackup = false;
  bool _isRestoringBackup = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.settings),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          // 1. Prominent Language Toggle (English / বাংলা)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.translate_outlined,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${s.languageSection} (English / বাংলা)',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.languageToggleSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      settings.isBangla ? 'বাংলা (Bangla)' : 'English',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      settings.isBangla
                          ? 'ইংরেজিতে ফিরতে বন্ধ করুন'
                          : 'Turn on for বাংলা interface',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    value: settings.isBangla,
                    onChanged: (useBangla) {
                      ref
                          .read(settingsProvider.notifier)
                          .setLanguageCode(useBangla ? 'bn' : 'en');
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Reminder Mode (Message Only / Voice Only / Both) + Test Voice
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.record_voice_over_outlined,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s.reminderModeSection,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.reminderModeSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ReminderModeOptionTile(
                    icon: Icons.notifications_outlined,
                    title: s.messageOnly,
                    subtitle: s.messageOnlyDesc,
                    selected: settings.reminderMode == ReminderMode.messageOnly,
                    enabled: !_isUpdatingAlarms,
                    onTap: () =>
                        _updateReminderMode(ReminderMode.messageOnly),
                  ),
                  const SizedBox(height: 8),
                  _ReminderModeOptionTile(
                    icon: Icons.volume_up_outlined,
                    title: s.voiceOnly,
                    subtitle: s.voiceOnlyDesc,
                    selected: settings.reminderMode == ReminderMode.voiceOnly,
                    enabled: !_isUpdatingAlarms,
                    onTap: () => _updateReminderMode(ReminderMode.voiceOnly),
                  ),
                  const SizedBox(height: 8),
                  _ReminderModeOptionTile(
                    icon: Icons.notifications_active_outlined,
                    title: s.bothMode,
                    subtitle: s.bothModeDesc,
                    selected: settings.reminderMode == ReminderMode.both,
                    enabled: !_isUpdatingAlarms,
                    onTap: () => _updateReminderMode(ReminderMode.both),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _testVoiceSample,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(s.testVoice),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. Custom Alarm Times & Before-Meal Offset
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.alarm_outlined,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s.alarmTimesSection,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_isUpdatingAlarms)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.alarmTimesSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _AlarmTimeTile(
                    icon: Icons.wb_sunny_outlined,
                    iconColor: const Color(0xFFB45309),
                    title: s.slotHeader(DoseSlot.morning),
                    timeLabel: settings.formattedTimeForSlot(DoseSlot.morning),
                    enabled: !_isUpdatingAlarms,
                    onTap: () => _pickSlotTime(DoseSlot.morning, settings),
                  ),
                  const SizedBox(height: 8),
                  _AlarmTimeTile(
                    icon: Icons.light_mode_outlined,
                    iconColor: const Color(0xFF0369A1),
                    title: s.slotHeader(DoseSlot.afternoon),
                    timeLabel: settings.formattedTimeForSlot(
                      DoseSlot.afternoon,
                    ),
                    enabled: !_isUpdatingAlarms,
                    onTap: () => _pickSlotTime(DoseSlot.afternoon, settings),
                  ),
                  const SizedBox(height: 8),
                  _AlarmTimeTile(
                    icon: Icons.nights_stay_outlined,
                    iconColor: const Color(0xFF5B21B6),
                    title: s.slotHeader(DoseSlot.night),
                    timeLabel: settings.formattedTimeForSlot(DoseSlot.night),
                    enabled: !_isUpdatingAlarms,
                    onTap: () => _pickSlotTime(DoseSlot.night, settings),
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  Text(
                    s.beforeMealOffsetTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.beforeMealOffsetSubtitle(
                      settings.beforeMealOffsetMinutes,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final offset
                          in AppSettings.supportedBeforeMealOffsets)
                        ChoiceChip(
                          label: Text(s.minutesShort(offset)),
                          selected: settings.beforeMealOffsetMinutes == offset,
                          onSelected: _isUpdatingAlarms
                              ? null
                              : (_) => _updateBeforeMealOffset(offset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _isUpdatingAlarms ? null : _resetDefaultAlarms,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(s.resetDefaultTimes),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 3. 1-Tap Local JSON Backup & Restore
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.save_alt_outlined,
                        color: theme.colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        s.backupAndRestore,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.backupSectionSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: (_isExportingBackup || _isRestoringBackup)
                        ? null
                        : _exportJsonBackup,
                    icon: _isExportingBackup
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.upload_file_outlined),
                    label: Text(s.exportBackupJson),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: (_isExportingBackup || _isRestoringBackup)
                        ? null
                        : _restoreJsonBackup,
                    icon: _isRestoringBackup
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.restore_outlined),
                    label: Text(s.restoreBackupJson),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _updateReminderMode(ReminderMode mode) async {
    setState(() => _isUpdatingAlarms = true);
    try {
      await ref.read(settingsProvider.notifier).updateReminderMode(mode);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.read(appStringsProvider).reminderModeUpdated),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update reminder mode: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAlarms = false);
      }
    }
  }

  Future<void> _testVoiceSample() async {
    final settings = ref.read(settingsProvider);
    final sampleText = VoiceReminderService.buildSampleTestText(
      settings.languageCode,
    );
    final fallbackText = VoiceReminderService.buildSampleTestText('en');
    final speaker = ref.read(voiceSpeakerProvider);
    final result = await speaker.speak(
      sampleText,
      languageCode: settings.languageCode,
      fallbackText: fallbackText,
    );
    if (!mounted) return;
    if (result.usedEnglishFallback) {
      final s = ref.read(appStringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.banglaVoiceFallbackNotice),
          action: SnackBarAction(
            label: s.installBanglaVoiceAction,
            onPressed: speaker.openSystemTtsSettings,
          ),
        ),
      );
    }
  }

  Future<void> _pickSlotTime(DoseSlot slot, AppSettings settings) async {
    final s = ref.read(appStringsProvider);
    final current = settings.timeForSlot(slot);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      helpText: s.slotHeader(slot),
    );
    if (picked == null) return;

    setState(() => _isUpdatingAlarms = true);
    try {
      await ref
          .read(settingsProvider.notifier)
          .updateSlotTime(
            slot: slot,
            hour: picked.hour,
            minute: picked.minute,
          );
      ref.invalidate(todayRemindersProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).alarmTimesUpdated)),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update alarm time: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAlarms = false);
      }
    }
  }

  Future<void> _updateBeforeMealOffset(int offsetMinutes) async {
    setState(() => _isUpdatingAlarms = true);
    try {
      await ref
          .read(settingsProvider.notifier)
          .updateBeforeMealOffset(offsetMinutes);
      ref.invalidate(todayRemindersProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).alarmTimesUpdated)),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update offset: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAlarms = false);
      }
    }
  }

  Future<void> _resetDefaultAlarms() async {
    setState(() => _isUpdatingAlarms = true);
    try {
      await ref.read(settingsProvider.notifier).resetAlarmTimesToDefaults();
      ref.invalidate(todayRemindersProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(appStringsProvider).alarmTimesUpdated)),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset alarm times: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAlarms = false);
      }
    }
  }

  Future<void> _exportJsonBackup() async {
    setState(() => _isExportingBackup = true);
    try {
      final backupPath = await ref
          .read(backupServiceProvider)
          .exportBackupToTempFile();

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(backupPath)],
          text: 'Medication Backup',
        ),
      );

      if (mounted) {
        final s = ref.read(appStringsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.backupExportedMessage(p.basename(backupPath))),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export backup: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isExportingBackup = false);
      }
    }
  }

  Future<void> _restoreJsonBackup() async {
    final s = ref.read(appStringsProvider);
    final backupService = ref.read(backupServiceProvider);

    PlatformFile? pickedFile;
    try {
      pickedFile = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file picker: $error')),
        );
      }
      return;
    }

    if (pickedFile == null) return;

    BackupPayload payload;
    try {
      if (pickedFile.path != null && pickedFile.path!.isNotEmpty) {
        payload = await backupService.readAndValidateFile(pickedFile.path!);
      } else {
        final bytes = await pickedFile.readAsBytes();
        payload = backupService.parseAndValidateJson(utf8.decode(bytes));
      }
    } on BackupFormatException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.invalidBackupFile)),
        );
      }
      return;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.invalidBackupFile)),
        );
      }
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.restoreConfirmTitle),
        content: Text(
          s.restoreConfirmBody(
            payload.profiles.length,
            payload.medicines.length,
            payload.doseLogs.length,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: Text(s.restoreNow),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isRestoringBackup = true);
    try {
      final currentSettings = ref.read(settingsProvider);
      await backupService.restoreBackup(
        payload: payload,
        settings: currentSettings,
      );

      final restoredProfiles = await ref
          .read(medicineRepositoryProvider)
          .getProfiles();
      final nextProfileId = restoredProfiles.isNotEmpty
          ? (restoredProfiles.first.id ?? Profile.defaultProfileId)
          : Profile.defaultProfileId;
      ref.read(activeProfileIdProvider.notifier).selectProfile(nextProfileId);
      ref.invalidate(profilesProvider);
      ref.invalidate(todayRemindersProvider);

      if (mounted) {
        final refreshedStrings = ref.read(appStringsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              refreshedStrings.backupRestoredMessage(
                restoredProfiles.length,
                payload.medicines.length,
              ),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not restore backup: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRestoringBackup = false);
      }
    }
  }
}

class _AlarmTimeTile extends StatelessWidget {
  const _AlarmTimeTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.timeLabel,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String timeLabel;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.cardBorder),
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(width: 12),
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
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      timeLabel,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.edit_outlined,
                      size: 14,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReminderModeOptionTile extends StatelessWidget {
  const _ReminderModeOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
          : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? primary : AppTheme.cardBorder,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? primary : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? primary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? primary : theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
