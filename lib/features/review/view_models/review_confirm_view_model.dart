import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/providers.dart';
import '../../../data/models/dose_slot.dart';
import '../../../data/models/extracted_medicine.dart';
import '../../../data/models/meal_relation.dart';
import '../../reminders/view_models/today_reminders_view_model.dart';

final reviewConfirmViewModelProvider =
    NotifierProvider<ReviewConfirmViewModel, ReviewConfirmState>(
      ReviewConfirmViewModel.new,
    );

/// Immutable state for Screen 2 (Review & Confirm safety gate).
class ReviewConfirmState {
  const ReviewConfirmState({
    this.medicines = const [],
    this.croppedImagePath,
    this.isManualEntry = false,
    this.isSaving = false,
    this.errorMessage,
  });

  final List<ExtractedMedicine> medicines;
  final String? croppedImagePath;
  final bool isManualEntry;
  final bool isSaving;
  final String? errorMessage;

  int get lowConfidenceCount =>
      medicines.where((med) => med.isLowConfidence).length;

  ReviewConfirmState copyWith({
    List<ExtractedMedicine>? medicines,
    String? croppedImagePath,
    bool clearImagePath = false,
    bool? isManualEntry,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ReviewConfirmState(
      medicines: medicines ?? this.medicines,
      croppedImagePath: clearImagePath
          ? null
          : (croppedImagePath ?? this.croppedImagePath),
      isManualEntry: isManualEntry ?? this.isManualEntry,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// ViewModel for Screen 2 (Review & Confirm): allows the family to verify and
/// edit every medicine before committing to SQLite and scheduling reminders.
class ReviewConfirmViewModel extends Notifier<ReviewConfirmState> {
  int _manualCounter = 0;

  @override
  ReviewConfirmState build() => const ReviewConfirmState();

  void loadDrafts(
    List<ExtractedMedicine> drafts, {
    String? croppedImagePath,
  }) {
    state = ReviewConfirmState(
      medicines: List<ExtractedMedicine>.unmodifiable(drafts),
      croppedImagePath: croppedImagePath,
      isManualEntry: false,
    );
  }

  /// Opens the review/entry screen pre-populated with one blank medicine card
  /// so the user can add medicines offline without using the camera or Gemini API.
  void startManualEntry() {
    _manualCounter++;
    final blankDraft = ExtractedMedicine(
      localId: 'manual_${DateTime.now().microsecondsSinceEpoch}_$_manualCounter',
      name: '',
      morning: 1,
      afternoon: 0,
      night: 1,
      mealRelation: MealRelation.afterMeal,
      durationDays: 7,
      confidence: ExtractionConfidence.high,
    );
    state = ReviewConfirmState(
      medicines: List<ExtractedMedicine>.unmodifiable([blankDraft]),
      isManualEntry: true,
    );
  }

  void updateName(String localId, String name) {
    _updateItem(localId, (item) => item.copyWith(name: name));
  }

  void updateBanglaName(String localId, String banglaName) {
    _updateItem(localId, (item) => item.copyWith(banglaName: banglaName));
  }

  void toggleSlot(String localId, DoseSlot slot) {
    _updateItem(localId, (item) {
      return switch (slot) {
        DoseSlot.morning => item.copyWith(morning: item.morning == 1 ? 0 : 1),
        DoseSlot.afternoon => item.copyWith(
          afternoon: item.afternoon == 1 ? 0 : 1,
        ),
        DoseSlot.night => item.copyWith(night: item.night == 1 ? 0 : 1),
      };
    });
  }

  void updateMealRelation(String localId, MealRelation relation) {
    _updateItem(localId, (item) => item.copyWith(mealRelation: relation));
  }

  void updateDurationDays(String localId, int durationDays) {
    final normalized = durationDays < 0 ? 0 : durationDays;
    _updateItem(localId, (item) => item.copyWith(durationDays: normalized));
  }

  void updateNotes(String localId, String notes) {
    _updateItem(localId, (item) => item.copyWith(notes: notes));
  }

  void updateStockCount(String localId, int stockCount) {
    final normalized = stockCount < 0 ? 0 : stockCount;
    _updateItem(localId, (item) => item.copyWith(stockCount: normalized));
  }

  /// Sets a custom reminder time for a specific [slot] on draft [localId].
  void updateSlotTime(
    String localId,
    DoseSlot slot, {
    required int hour,
    required int minute,
  }) {
    _updateItem(localId, (item) {
      final nextTimes = Map<DoseSlot, ({int hour, int minute})>.from(
        item.customSlotTimes,
      );
      nextTimes[slot] = (hour: hour, minute: minute);
      return item.copyWith(customSlotTimes: nextTimes);
    });
  }

  void setPillImagePath(String localId, String? pillImagePath) {
    _updateItem(
      localId,
      (item) => pillImagePath == null
          ? item.copyWith(clearPillImagePath: true)
          : item.copyWith(pillImagePath: pillImagePath),
    );
  }

  /// Picks a pill/strip photo from Camera or Gallery, saves it locally under
  /// `<AppDocuments>/pill_images/`, and attaches the file path to [localId].
  Future<void> attachPillImage(String localId, ImageSource source) async {
    try {
      final savedPath = await ref
          .read(imageCaptureServiceProvider)
          .pickAndSavePillImage(source: source);
      if (savedPath != null) {
        setPillImagePath(localId, savedPath);
      }
    } catch (error) {
      state = state.copyWith(
        errorMessage: 'Could not attach pill photo: $error',
      );
    }
  }

  void removeMedicine(String localId) {
    state = state.copyWith(
      medicines: state.medicines
          .where((item) => item.localId != localId)
          .toList(growable: false),
      clearError: true,
    );
  }

  void addBlankMedicine() {
    _manualCounter++;
    final newDraft = ExtractedMedicine(
      localId: 'manual_${DateTime.now().microsecondsSinceEpoch}_$_manualCounter',
      name: '',
      morning: 1,
      afternoon: 0,
      night: 1,
      mealRelation: MealRelation.afterMeal,
      durationDays: 7,
      confidence: ExtractionConfidence.high,
    );
    state = state.copyWith(
      medicines: [...state.medicines, newDraft],
      clearError: true,
    );
  }

  /// Validates all cards, saves to SQLite under the currently active profile,
  /// schedules daily local notifications, and refreshes Today's Reminders.
  Future<int?> saveAndSchedule() async {
    final validationError = _validateDrafts(state.medicines);
    if (validationError != null) {
      state = state.copyWith(errorMessage: validationError);
      return null;
    }

    state = state.copyWith(isSaving: true, clearError: true);

    try {
      final activeProfileId = ref.read(activeProfileIdProvider);
      final currentSettings = ref.read(settingsProvider);
      final savedCount = await ref
          .read(medicineRepositoryProvider)
          .saveAndScheduleMedicines(
            state.medicines,
            profileId: activeProfileId,
            settings: currentSettings,
          );

      ref.invalidate(todayRemindersProvider);
      state = const ReviewConfirmState();
      return savedCount;
    } catch (error) {
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save reminders: $error',
      );
      return null;
    }
  }

  void _updateItem(
    String localId,
    ExtractedMedicine Function(ExtractedMedicine item) transform,
  ) {
    final updated = [
      for (final item in state.medicines)
        if (item.localId == localId) transform(item) else item,
    ];
    state = state.copyWith(medicines: updated, clearError: true);
  }

  String? _validateDrafts(List<ExtractedMedicine> drafts) {
    if (drafts.isEmpty) {
      return 'Add at least one medicine before saving.';
    }
    for (var i = 0; i < drafts.length; i++) {
      final med = drafts[i];
      if (med.name.trim().isEmpty) {
        return 'Medicine #${i + 1} is missing a name. Please fill it in or remove the card.';
      }
      if (!med.hasAtLeastOneDose) {
        return '"${med.name.trim()}" needs at least one dose time (Morning, Afternoon, or Night).';
      }
    }
    return null;
  }
}
