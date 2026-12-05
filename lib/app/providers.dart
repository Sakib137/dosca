import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/app_database.dart';
import '../core/services/gemini_prescription_service.dart';
import '../core/services/image_capture_service.dart';
import '../core/services/notification_service.dart';
import '../core/services/pdf_summary_service.dart';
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

final medicineRepositoryProvider = Provider<MedicineRepository>((ref) {
  return MedicineRepository(
    database: ref.watch(appDatabaseProvider),
    notificationScheduler: ref.watch(notificationSchedulerProvider),
  );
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
    final updated = await repository.updateProfileReminderTimes(
      profile: profile,
      morningHour: morningHour,
      morningMinute: morningMinute,
      afternoonHour: afternoonHour,
      afternoonMinute: afternoonMinute,
      nightHour: nightHour,
      nightMinute: nightMinute,
      applyToExisting: applyToExisting,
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
