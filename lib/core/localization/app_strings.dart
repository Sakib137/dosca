import '../../data/models/dose_slot.dart';
import '../../data/models/meal_relation.dart';

/// Lightweight, zero-boilerplate localization helper driven by
/// `settingsProvider.languageCode` (`'en'` or `'bn'`).
class AppStrings {
  const AppStrings(this.languageCode);

  final String languageCode;

  bool get isBangla => languageCode == 'bn';

  String _t(String en, String bn) => isBangla ? bn : en;

  // --- Slots & Meal Relations ---
  String slotName(DoseSlot slot) => switch (slot) {
    DoseSlot.morning => _t('Morning', 'সকাল'),
    DoseSlot.afternoon => _t('Afternoon', 'দুপুর'),
    DoseSlot.night => _t('Night', 'রাত'),
  };

  String slotHeader(DoseSlot slot) => isBangla
      ? '${slotName(slot)} (${slot.label})'
      : '${slot.label} (${slot.banglaLabel})';

  String mealRelationLabel(MealRelation relation) => switch (relation) {
    MealRelation.beforeMeal => _t('Before Meal', 'খাবার আগে'),
    MealRelation.afterMeal => _t('After Meal', 'খাবার পরে'),
    MealRelation.anytime => _t('Anytime', 'যেকোনো সময়'),
  };

  String mealRelationPill(MealRelation relation) => isBangla
      ? mealRelationLabel(relation)
      : '${relation.label} (${relation.banglaLabel})';

  // --- Core Navigation & Home ---
  String get todaysReminders => _t("Today's Reminders", 'আজকের ওষুধের রিমাইন্ডার');
  String get splashTagline => _t(
    'Offline Prescription & Medicine Reminder',
    'অফলাইন প্রেসক্রিপশন ও ওষুধের রিমাইন্ডার',
  );
  String get allSlots => _t('All', 'সবগুলো');
  String get nowBadge => _t('Now', 'এখন');
  String get dailyProgress => _t('Daily Progress', 'আজকের অগ্রগতি');
  String takenOfTotal(int taken, int total) =>
      _t('$taken of $total taken', '$total টির মধ্যে $taken টি খাওয়া হয়েছে');
  String takenRatio(int taken, int total) =>
      _t('$taken/$total taken', '$taken/$total খাওয়া হয়েছে');

  String get taken => _t('Taken', 'খাওয়া হয়েছে');
  String get skipped => _t('Skipped', 'বাদ দেওয়া হয়েছে');

  String get noMedicinesYet =>
      _t('No medicine reminders yet', 'এখনো কোনো ওষুধের রিমাইন্ডার নেই');
  String emptyRemindersHint(String profileName) => _t(
    'Tap "+" below to scan a prescription or add a medicine manually for $profileName. Saved reminders work completely offline.',
    '$profileName-এর জন্য প্রেসক্রিপশন স্ক্যান করতে বা নিজে ওষুধ যোগ করতে নিচের "+" বাটনে ট্যাপ করুন। সব রিমাইন্ডার সম্পূর্ণ অফলাইনে কাজ করে।',
  );
  String noMedicinesForSlot(DoseSlot slot) => _t(
    'No medicines scheduled for ${slot.label.toLowerCase()}.',
    '${slotName(slot)} বেলার জন্য কোনো ওষুধ নেই।',
  );

  String get addButton => _t('Add', 'যোগ করুন');
  String get addMedicineFab => _t('Add', 'ওষুধ যোগ');
  String get addMedicineTooltip =>
      _t('Scan prescription or add medicine manually', 'প্রেসক্রিপশন স্ক্যান বা নিজে যোগ করুন');
  String get scanPrescription => _t('Scan Prescription', 'প্রেসক্রিপশন স্ক্যান করুন');
  String get scanPrescriptionSubtitle => _t(
    'Use Camera or Gallery to read a printed or handwritten prescription',
    'ক্যামেরা বা গ্যালারি থেকে প্রিন্ট বা হাতে লেখা প্রেসক্রিপশন পড়ুন',
  );
  String get addManually => _t('Add Manually', 'নিজে যোগ করুন');
  String get addManuallySubtitle => _t(
    'Enter medicine details directly without camera or internet',
    'ক্যামেরা বা ইন্টারনেট ছাড়াই সরাসরি ওষুধের তথ্য লিখুন',
  );

  // --- Low Stock, Refill, Export PDF, Settings ---
  String get lowStock => _t('Low Stock', 'ওষুধ শেষের পথে');
  String lowStockBadge(int remaining) =>
      _t('Low Stock ($remaining left)', 'ওষুধ শেষের পথে ($remaining টি বাকি)');
  String unitsLeft(int remaining) => _t('$remaining left', '$remaining টি বাকি');
  String lowStockBanner(int count, String profileName) => _t(
    '$count medicine${count == 1 ? '' : 's'} running low for $profileName',
    '$profileName-এর $count টি ওষুধ শেষের পথে',
  );
  String get refillList => _t('Refill List', 'রিফিল তালিকা');
  String refillCountButton(int count) =>
      _t('Refill ($count)', 'রিফিল ($count)');
  String noLowStockMessage(String profileName) => _t(
    'No low-stock medicines for $profileName right now.',
    '$profileName-এর কোনো ওষুধ এখনো শেষের পথে নয়।',
  );

  String get exportPdf => _t('Export PDF', 'পিডিএফ রিপোর্ট');
  String get settings => _t('Settings', 'সেটিংস');
  String get reminderTimes => _t('Reminder Times', 'রিমাইন্ডারের সময়');
  String get backupAndRestore => _t('Backup & Restore', 'ব্যাকআপ ও রিস্টোর');

  // --- Family Profiles ---
  String get addFamilyProfile => _t('Add Family Profile', 'পরিবারের সদস্য যোগ করুন');
  String get nameLabel => _t('Name', 'নাম');
  String get nameHint => _t('e.g., Abbu, Ammu, Rina', 'যেমন: আব্বু, আম্মু, রিনা');
  String get relationLabel => _t('Relation', 'সম্পর্ক');
  String get relationHint =>
      _t('e.g., Father, Mother, Child', 'যেমন: বাবা, মা, সন্তান');
  String get pleaseEnterName => _t('Please enter a name.', 'দয়া করে একটি নাম লিখুন।');
  String profileLabel(String name, String relation) =>
      _t('Profile: $name ($relation)', 'প্রোফাইল: $name ($relation)');
  String switchedToProfile(String name) =>
      _t('Switched to $name.', '$name প্রোফাইলে পরিবর্তন করা হয়েছে।');

  // --- Medicine Card Menu & Dialogs ---
  String get medicineOptions => _t('Medicine options', 'ওষুধের অপশন');
  String get changeReminderTime =>
      _t('Change reminder time', 'রিমাইন্ডারের সময় পরিবর্তন');
  String get editPhotoAndStock =>
      _t('Edit photo & stock', 'ছবি ও স্টক সম্পাদনা');
  String get stopReminder => _t('Stop reminder', 'রিমাইন্ডার বন্ধ করুন');
  String get stopReminderTitle =>
      _t('Stop reminder?', 'রিমাইন্ডার বন্ধ করবেন?');
  String stopReminderBody(String medName) => _t(
    'Stop daily reminders for "$medName"? All scheduled notifications for this medicine will be cancelled.',
    '"$medName"-এর দৈনিক রিমাইন্ডার বন্ধ করবেন? এর সব নোটিফিকেশন বাতিল হয়ে যাবে।',
  );
  String stoppedRemindersFor(String medName) => _t(
    'Stopped reminders for $medName.',
    '$medName-এর রিমাইন্ডার বন্ধ করা হয়েছে।',
  );
  String get stop => _t('Stop', 'বন্ধ করুন');
  String get cancel => _t('Cancel', 'বাতিল');
  String get save => _t('Save', 'সংরক্ষণ');
  String get retry => _t('Retry', 'আবার চেষ্টা করুন');
  String get couldNotLoadReminders =>
      _t('Could not load reminders', 'রিমাইন্ডার লোড করা যায়নি');

  String durationRemaining(int? remainingDays) {
    if (remainingDays == null) {
      return _t('Ongoing (চলবে)', 'চলবে');
    }
    if (remainingDays == 1) {
      return _t('1 day left', '১ দিন বাকি');
    }
    return _t('$remainingDays days left', '$remainingDays দিন বাকি');
  }

  // --- Scan & Crop Screen ---
  String get privacyFirst => _t('Privacy First', 'গোপনীয়তা প্রথম');
  String get cropHelperText => _t(
    'Crop to show only the medicine list (hide personal info).',
    'শুধুমাত্র ওষুধের তালিকা রেখে ক্রপ করুন (ব্যক্তিগত তথ্য লুকান)।',
  );
  String get camera => _t('Camera', 'ক্যামেরা');
  String get gallery => _t('Gallery', 'গ্যালারি');
  String get cropPhoto => _t('Crop Photo', 'ছবি ক্রপ করুন');
  String get croppedMedicineList =>
      _t('Cropped Medicine List', 'ক্রপ করা ওষুধের তালিকা');
  String get recrop => _t('Re-crop', 'আবার ক্রপ করুন');
  String get readingPrescription =>
      _t('Reading prescription...', 'প্রেসক্রিপশন পড়া হচ্ছে...');
  String get extractingSubtitle => _t(
    'Extracting English, Bangla, and handwritten doses.',
    'ইংরেজি, বাংলা এবং হাতে লেখা ডোজ শনাক্ত করা হচ্ছে।',
  );
  String get extractMedicines =>
      _t('Extract Medicines', 'ওষুধের তালিকা বের করুন');
  String get captureOrPickTitle =>
      _t('Capture or pick a prescription', 'প্রেসক্রিপশনের ছবি তুলুন বা বাছাই করুন');
  String get captureOrPickSubtitle => _t(
    'After choosing a photo, the crop tool will open automatically. Keep only the medicine list inside the frame.',
    'ছবি বাছাই করার পর ক্রপ টুল স্বয়ংক্রিয়ভাবে খুলবে। ফ্রেমের ভেতর শুধু ওষুধের তালিকা রাখুন।',
  );

  // --- Review & Confirm / Manual Entry ---
  String get reviewAndConfirm => _t('Review & Confirm', 'যাচাই ও নিশ্চিত করুন');
  String get addMedicineTitle => _t('Add Manually', 'নিজে যোগ করুন');
  String get viewRx => _t('View Rx', 'প্রেসক্রিপশন দেখুন');
  String get safetyDisclaimer => _t(
    'Please verify all doses against your original prescription before saving.',
    'সংরক্ষণের আগে মূল প্রেসক্রিপশনের সাথে সব ডোজ মিলিয়ে নিন।',
  );
  String medicinesDetected(int count) => _t(
    '$count medicine${count == 1 ? '' : 's'} detected',
    '$count টি ওষুধ পাওয়া গেছে',
  );
  String medicinesToAdd(int count) => _t(
    '$count medicine${count == 1 ? '' : 's'} ready to add',
    '$count টি ওষুধ যোগ করার জন্য প্রস্তুত',
  );
  String needReviewCount(int count) =>
      _t('$count need review', '$count টি যাচাই প্রয়োজন');
  String get lowConfidenceDoubleCheck =>
      _t('Low confidence — double-check', 'কম নিশ্চিত — ভালোভাবে যাচাই করুন');
  String medicineNumber(int index) =>
      _t('Medicine #${index + 1}', 'ওষুধ #${index + 1}');
  String get medicineNameLabel => _t('Medicine Name', 'ওষুধের নাম');
  String get medicineNameHint =>
      _t('e.g., Napa Extra 500mg', 'যেমন: Napa Extra 500mg');
  String get dosagePattern => _t('Dosage Pattern', 'খাওয়ার নিয়ম');
  String get mealTiming => _t('Meal Timing', 'খাবারের সময়');
  String get durationDays => _t('Duration (days)', 'মেয়াদ (দিন)');
  String get ongoing => _t('Ongoing', 'চলবে');
  String get totalTabletsBought =>
      _t('Total Tablets/Units Bought', 'মোট কেনা ট্যাবলেট/সংখ্যা');
  String get totalTabletsHint => _t(
    'Optional (leave empty or 0 for untracked)',
    'ঐচ্ছিক (হিসাব না রাখতে চাইলে ০ বা খালি রাখুন)',
  );
  String get attachPillPhoto =>
      _t('Attach Pill/Strip Photo', 'ওষুধের পাতার ছবি যোগ করুন');
  String get pillPhotoAttached =>
      _t('Pill/Strip Photo Attached', 'ওষুধের পাতার ছবি যুক্ত হয়েছে');
  String get tapPhotoToPreview =>
      _t('Tap photo to preview', 'বড় করে দেখতে ছবিতে ট্যাপ করুন');
  String get change => _t('Change', 'পরিবর্তন');
  String get remove => _t('Remove', 'মুছুন');
  String get notesOptional => _t('Notes (optional)', 'নোট (ঐচ্ছিক)');
  String get notesHint => _t(
    'e.g., 30 mins before breakfast, 2 tsp',
    'যেমন: নাস্তার ৩০ মিনিট আগে, ২ চামচ',
  );
  String get addMissingMedicine =>
      _t('Add Missing Medicine', 'আরও ওষুধ যোগ করুন');
  String get saveAndSchedule =>
      _t('Save & Schedule', 'সংরক্ষণ ও রিমাইন্ডার সেট করুন');
  String get saving => _t('Saving...', 'সংরক্ষণ হচ্ছে...');
  String get setTime => _t('Set time', 'সময় দিন');
  String get takePhotoCamera =>
      _t('Take Photo with Camera', 'ক্যামেরা দিয়ে ছবি তুলুন');
  String get chooseFromGallery =>
      _t('Choose from Gallery', 'গ্যালারি থেকে বাছাই করুন');
  String savedForProfile(int count, String profileName) => _t(
    'Saved $count medicine${count == 1 ? '' : 's'} for $profileName and scheduled daily reminders.',
    '$profileName-এর জন্য $count টি ওষুধ সংরক্ষণ ও রিমাইন্ডার সেট করা হয়েছে।',
  );

  // --- Settings Screen ---
  String get languageSection => _t('Language', 'ভাষা');
  String get languageToggleSubtitle =>
      _t('Switch app interface between English and বাংলা', 'ইংরেজি ও বাংলা ভাষার মধ্যে পরিবর্তন করুন');
  String get alarmTimesSection => _t('Alarm Times', 'অ্যালার্মের সময়');
  String get alarmTimesSubtitle => _t(
    'Changing any time or offset immediately reschedules all active reminders across every profile.',
    'যেকোনো সময় বা খাবারের আগের ব্যবধান পরিবর্তন করলে সব প্রোফাইলের সক্রিয় রিমাইন্ডার সাথে সাথে আপডেট হবে।',
  );
  String get beforeMealOffsetTitle =>
      _t('Before-Meal Reminder Offset', 'খাবারের আগের রিমাইন্ডার ব্যবধান');
  String beforeMealOffsetSubtitle(int mins) => _t(
    'Before-meal medicines will alert $mins minutes earlier',
    'খাবার আগের ওষুধ $mins মিনিট আগে অ্যালার্ম দেবে',
  );
  String minutesShort(int mins) => _t('$mins min', '$mins মি.');
  String get alarmTimesUpdated => _t(
    'Alarm times updated and all active reminders rescheduled.',
    'অ্যালার্মের সময় আপডেট এবং সব সক্রিয় রিমাইন্ডার পুনরায় সেট করা হয়েছে।',
  );
  String get resetDefaultTimes => _t(
    'Reset to defaults (8:30 AM / 2:00 PM / 9:30 PM)',
    'ডিফল্ট সময়ে ফিরিয়ে নিন (৮:৩০ / ২:০০ / ৯:৩০)',
  );

  // --- Backup & Restore ---
  String get backupSectionSubtitle => _t(
    'Export all family profiles, medicines, and dose history as a local JSON file, or restore from a saved backup offline.',
    'সব প্রোফাইল, ওষুধ ও খাওয়ার ইতিহাস অফলাইনে JSON ফাইল হিসেবে ব্যাকআপ নিন অথবা আগের ব্যাকআপ রিস্টোর করুন।',
  );
  String get exportBackupJson =>
      _t('Export Backup (JSON)', 'ব্যাকআপ এক্সপোর্ট (JSON)');
  String get restoreBackupJson =>
      _t('Restore Backup (JSON)', 'ব্যাকআপ রিস্টোর (JSON)');
  String get restoreConfirmTitle =>
      _t('Replace current local data?', 'বর্তমান ডেটা প্রতিস্থাপন করবেন?');
  String restoreConfirmBody(int profiles, int medicines, int logs) => _t(
    'Restoring this backup will replace all current profiles, medicines, and dose history on this device with $profiles profile(s), $medicines medicine(s), and $logs dose log(s). Continue?',
    'এই ব্যাকআপ রিস্টোর করলে বর্তমান সব প্রোফাইল, ওষুধ ও ইতিহাস মুছে গিয়ে $profiles টি প্রোফাইল, $medicines টি ওষুধ এবং $logs টি লগ যুক্ত হবে। চালিয়ে যেতে চান?',
  );
  String get restoreNow => _t('Restore', 'রিস্টোর করুন');
  String backupExportedMessage(String fileName) =>
      _t('Backup saved: $fileName', 'ব্যাকআপ সংরক্ষিত হয়েছে: $fileName');
  String backupRestoredMessage(int profiles, int medicines) => _t(
    'Backup restored ($profiles profiles, $medicines medicines) and reminders rescheduled.',
    'ব্যাকআপ রিস্টোর হয়েছে ($profiles টি প্রোফাইল, $medicines টি ওষুধ) এবং রিমাইন্ডার পুনরায় সেট করা হয়েছে।',
  );
  String get invalidBackupFile => _t(
    'Invalid or corrupted backup file. Please choose a valid Dosca JSON backup.',
    'অকার্যকর বা নষ্ট ব্যাকআপ ফাইল। সঠিক JSON ব্যাকআপ ফাইল বাছাই করুন।',
  );

  // --- Offline Voice / TTS & Reminder Mode ---
  String get reminderModeSection => _t('Reminder Mode', 'রিমাইন্ডার মোড');
  String get reminderModeSubtitle => _t(
    'Choose how reminders alert you. Voice is generated offline from your saved medicines (no recording needed).',
    'রিমাইন্ডার কীভাবে কাজ করবে তা বেছে নিন। সংরক্ষিত ওষুধ থেকে অফলাইনে স্বয়ংক্রিয়ভাবে ভয়েস তৈরি হয়।',
  );
  String get messageOnly => _t('Message Only', 'শুধু মেসেজ');
  String get messageOnlyDesc => _t(
    'Standard text notifications only',
    'শুধুমাত্র সাধারণ টেক্সট নোটিফিকেশন',
  );
  String get voiceOnly => _t('Voice Only', 'শুধু ভয়েস');
  String get voiceOnlyDesc => _t(
    'Speaks aloud automatically at reminder time (no tap needed)',
    'সময়ে হলেই নিজে থেকে ভয়েসে বলবে (ট্যাপ করার প্রয়োজন নেই)',
  );
  String get bothMode => _t('Both', 'উভয়ই');
  String get bothModeDesc => _t(
    'Shows notification and speaks aloud automatically at reminder time',
    'নোটিফিকেশন দেখাবে এবং সময় হলেই নিজে থেকে ভয়েসে বলবে',
  );
  String get testVoice => _t('Test Voice', 'ভয়েস পরীক্ষা করুন');
  String get banglaVoiceFallbackNotice => _t(
    'Bangla TTS voice pack is not installed on this phone, so English was spoken. Tap Install to add Bangla voice.',
    'এই ফোনে বাংলা ভয়েস প্যাক ইনস্টল করা নেই, তাই ইংরেজিতে বলা হয়েছে। বাংলা ভয়েস যোগ করতে সেটিংসে যান।',
  );
  String get installBanglaVoiceAction => _t('TTS Settings', 'ভয়েস সেটিংস');
  String get speakReminderTooltip =>
      _t('Listen to medicine reminder', 'ওষুধের রিমাইন্ডার শুনুন');
  String get banglaPronunciationLabel =>
      _t('Bangla Pronunciation (optional)', 'বাংলা উচ্চারণ (ভয়েসের জন্য)');
  String get banglaPronunciationHint =>
      _t('e.g., নাপা এক্সট্রা ৫০০ মিলিগ্রাম', 'যেমন: নাপা এক্সট্রা ৫০০ মিলিগ্রাম');
  String get reminderModeUpdated => _t(
    'Reminder mode updated and active notifications refreshed.',
    'রিমাইন্ডার মোড আপডেট এবং সক্রিয় নোটিফিকেশন পুনরায় সেট করা হয়েছে।',
  );
}
