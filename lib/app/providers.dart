import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/app_database.dart';
import '../core/localization/app_strings.dart';
import '../core/services/backup_service.dart';
import '../core/services/gemini_prescription_service.dart';
import '../core/services/image_capture_service.dart';
import '../core/services/notification_service.dart';
import '../core/services/pdf_summary_service.dart';
import '../core/services/settings_service.dart';
import '../core/services/voice_reminder_service.dart';
import '../data/models/dose_slot.dart';
import '../data/models/profile.dart';
import '../data/repositories/medicine_repository.dart';

final appDatabaseProvider = Provider<MedicineStorage>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final notificationSchedulerProvider = Provider<NotificationScheduler>((ref) {
  return LocalNotificationService();
});

final voiceSpeakerProvider = Provider<VoiceSpeaker>((ref) {
  final service = VoiceReminderService();
  ref.onDispose(service.dispose);
  return service;
});

final geminiPrescriptionServiceProvider = Provider<GeminiPrescriptionService>((
  ref,
) {
  return GeminiPrescriptionService();
});

final imageCaptureServiceProvider = Provider<ImageCaptureService>((ref) {
  return ImageCaptureService();
});

final pdfSummaryServiceProvider = Provider<PdfSummaryService>((ref) {
  return PdfSummaryService();
});

final settingsServiceProvider = Provider<SettingsService>((ref) {
  return SettingsService();
});

/// Preloaded settings injected from `main.dart` (defaults to `AppSettings()` in tests).
final initialSettingsProvider = Provider<AppSettings>((ref) {
  return const AppSettings();
});

final medicineRepositoryProvider = Provider<MedicineRepository>((ref) {
  return MedicineRepository(
    database: ref.watch(appDatabaseProvider),
    notificationScheduler: ref.watch(notificationSchedulerProvider),
  );
});

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(
    database: ref.watch(appDatabaseProvider),
    notificationScheduler: ref.watch(notificationSchedulerProvider),
  );
});

/// Manages offline alarm time defaults, before-meal offset, and UI language
/// (`en` / `bn`), persisting to `shared_preferences` and automatically
/// rescheduling all active local notifications whenever alarm settings change.
class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(initialSettingsProvider);

  Future<void> setLanguageCode(String languageCode) async {
    final normalized = languageCode == 'bn' ? 'bn' : 'en';
    if (state.languageCode == normalized) return;
    final next = state.copyWith(languageCode: normalized);
    state = next;
    await ref.read(settingsServiceProvider).save(next);
    await ref
        .read(medicineRepositoryProvider)
        .rescheduleAllActiveReminders(next);
  }

  Future<void> updateReminderMode(ReminderMode mode) async {
    if (state.reminderMode == mode) return;
    final next = state.copyWith(reminderMode: mode);
    await _saveAndRescheduleAll(next);
  }

  Future<void> updateSlotTime({
    required DoseSlot slot,
    required int hour,
    required int minute,
  }) async {
    final next = switch (slot) {
      DoseSlot.morning => state.copyWith(
        morningHour: hour,
        morningMinute: minute,
      ),
      DoseSlot.afternoon => state.copyWith(
        afternoonHour: hour,
        afternoonMinute: minute,
      ),
      DoseSlot.night => state.copyWith(nightHour: hour, nightMinute: minute),
    };
    await _saveAndRescheduleAll(next);
  }

  Future<void> updateBeforeMealOffset(int offsetMinutes) async {
    if (!AppSettings.supportedBeforeMealOffsets.contains(offsetMinutes)) {
      return;
    }
    if (state.beforeMealOffsetMinutes == offsetMinutes) return;
    final next = state.copyWith(beforeMealOffsetMinutes: offsetMinutes);
    await _saveAndRescheduleAll(next);
  }

  Future<void> resetAlarmTimesToDefaults() async {
    final next = AppSettings(
      languageCode: state.languageCode,
      reminderMode: state.reminderMode,
      beforeMealOffsetMinutes: 30,
    );
    await _saveAndRescheduleAll(next);
  }

  Future<void> _saveAndRescheduleAll(AppSettings next) async {
    state = next;
    await ref.read(settingsServiceProvider).save(next);
    await ref
        .read(medicineRepositoryProvider)
        .rescheduleAllActiveReminders(next);
    ref.invalidate(profilesProvider);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Reactive UI string helper updated immediately whenever `settingsProvider.languageCode` toggles.
final appStringsProvider = Provider<AppStrings>((ref) {
  final languageCode = ref.watch(
    settingsProvider.select((s) => s.languageCode),
  );
  return AppStrings(languageCode);
});

/// Holds the currently selected family profile ID (defaults to `1` = Self).
class ActiveProfileIdNotifier extends Notifier<int> {
  @override
  int build() => Profile.defaultProfileId;

  void selectProfile(int profileId) {
    if (state != profileId) {
      state = profileId;
    }
  }
}

final activeProfileIdProvider = NotifierProvider<ActiveProfileIdNotifier, int>(
  ActiveProfileIdNotifier.new,
);

/// Loads all family profiles from SQLite and allows adding new family members.
class ProfilesNotifier extends AsyncNotifier<List<Profile>> {
  @override
  FutureOr<List<Profile>> build() {
    return ref.watch(medicineRepositoryProvider).getProfiles();
  }

  /// Inserts a new profile into SQLite, refreshes the profile list, and
  /// switches [activeProfileIdProvider] to the newly created profile.
  Future<Profile> addProfile({
    required String name,
    required String relation,
  }) async {
    final repository = ref.read(medicineRepositoryProvider);
    final created = await repository.createProfile(
      name: name,
      relation: relation,
    );
    final updatedList = await repository.getProfiles();
    state = AsyncData(updatedList);
    if (created.id != null) {
      ref.read(activeProfileIdProvider.notifier).selectProfile(created.id!);
    }
    return created;
  }

  /// Saves customized Morning / Afternoon / Night reminder times for [profile]
  /// and optionally reschedules existing active reminders for that profile.
  Future<Profile> updateReminderTimes({
    required Profile profile,
    required int morningHour,
    required int morningMinute,
    required int afternoonHour,
    required int afternoonMinute,
    required int nightHour,
    required int nightMinute,
    bool applyToExisting = true,
  }) async {
    final repository = ref.read(medicineRepositoryProvider);
    final currentSettings = ref.read(settingsProvider);
    final updated = await repository.updateProfileReminderTimes(
      profile: profile,
      morningHour: morningHour,
      morningMinute: morningMinute,
      afternoonHour: afternoonHour,
      afternoonMinute: afternoonMinute,
      nightHour: nightHour,
      nightMinute: nightMinute,
      applyToExisting: applyToExisting,
      settings: currentSettings,
    );
    final updatedList = await repository.getProfiles();
    state = AsyncData(updatedList);
    return updated;
  }
}

final profilesProvider = AsyncNotifierProvider<ProfilesNotifier, List<Profile>>(
  ProfilesNotifier.new,
);

/// Resolves the currently active [Profile] object (falling back to default `Self`).
final activeProfileProvider = Provider<Profile>((ref) {
  final activeId = ref.watch(activeProfileIdProvider);
  final profiles = ref.watch(profilesProvider).asData?.value;
  if (profiles != null) {
    for (final profile in profiles) {
      if (profile.id == activeId) return profile;
    }
    if (profiles.isNotEmpty) return profiles.first;
  }
  return const Profile(
    id: Profile.defaultProfileId,
    name: 'Self',
    relation: 'Self',
  );
});
