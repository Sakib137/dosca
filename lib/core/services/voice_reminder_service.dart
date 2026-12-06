import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../data/models/dose_slot.dart';
import '../../data/models/medicine.dart';

/// Result returned when triggering an immediate spoken reminder.
class SpeakResult {
  const SpeakResult({
    required this.ok,
    this.usedEnglishFallback = false,
  });

  final bool ok;

  /// `true` when Bangla was requested but the device lacked Bangla TTS data,
  /// so the English fallback phrase was spoken instead of staying silent.
  final bool usedEnglishFallback;
}

/// Abstraction over offline Text-to-Speech so ViewModels and widgets remain
/// fully unit-testable without invoking native TTS platform channels.
abstract interface class VoiceSpeaker {
  Future<SpeakResult> speak(
    String text, {
    required String languageCode,
    String? fallbackText,
  });

  Future<SpeakResult> speakMedicineDose({
    required Medicine medicine,
    required DoseSlot slot,
    required String languageCode,
    String? profileName,
  });

  Future<void> openSystemTtsSettings();

  Future<void> stop();

  Future<void> dispose();
}

/// Offline-only Text-to-Speech service.
///
/// On Android, speaks directly through our native Kotlin `TextToSpeech`
/// MethodChannel (ensuring `OnInitListener` readiness, `STREAM_MUSIC`, and
/// automatic English fallback when Bangla TTS data isn't installed yet).
/// On non-Android platforms, falls back cleanly to `flutter_tts`.
class VoiceReminderService implements VoiceSpeaker {
  VoiceReminderService({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  static const MethodChannel voiceChannel = MethodChannel(
    'com.example.dosca/voice_alarm',
  );

  final FlutterTts _tts;
  bool _configured = false;
  String? _activeTtsLocale;

  /// Builds a clear, natural spoken reminder sentence in English (`'en'`) or
  /// Bangla (`'bn'`), using phonetic `banglaName` when speaking Bangla.
  static String buildSpokenDoseText({
    required Medicine medicine,
    required DoseSlot slot,
    required String languageCode,
    String? profileName,
  }) {
    final trimmedProfile = profileName?.trim() ?? '';
    final includeProfile =
        trimmedProfile.isNotEmpty && trimmedProfile.toLowerCase() != 'self';
    final spokenName = medicine.spokenNameFor(languageCode).trim();

    if (languageCode == 'bn') {
      final slotPhrase = switch (slot) {
        DoseSlot.morning => 'সকালের ওষুধ',
        DoseSlot.afternoon => 'দুপুরের ওষুধ',
        DoseSlot.night => 'রাতের ওষুধ',
      };
      final mealPhrase = medicine.mealRelation.banglaLabel;
      final prefix = includeProfile ? '$trimmedProfile-এর ' : '';
      return '$prefix$slotPhrase: $spokenName, $mealPhrase।';
    }

    final mealPhrase = medicine.mealRelation.label.toLowerCase();
    final forProfile = includeProfile ? ' for $trimmedProfile' : '';
    return '${slot.label} medicine$forProfile: $spokenName, $mealPhrase.';
  }

  /// Builds a short sample phrase for the "Test Voice" button in Settings.
  static String buildSampleTestText(String languageCode) {
    if (languageCode == 'bn') {
      return 'সকালের ওষুধ: নাপা এক্সট্রা ৫০০ মিলিগ্রাম, খাবার পরে।';
    }
    return 'Morning medicine: Napa Extra 500mg, after meal.';
  }

  Future<void> _ensureFlutterTtsConfigured() async {
    if (_configured) return;
    try {
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(0.38);
      _configured = true;
    } on MissingPluginException {
      _configured = false;
    } on PlatformException {
      _configured = false;
    }
  }

  Future<void> _selectFlutterTtsLanguage(String languageCode) async {
    final candidates = languageCode == 'bn'
        ? const ['bn-BD', 'bn-IN', 'bn']
        : const ['en-US', 'en-GB', 'en'];

    if (_activeTtsLocale != null &&
        candidates.any(
          (c) => c.toLowerCase() == _activeTtsLocale!.toLowerCase(),
        )) {
      return;
    }

    try {
      for (final locale in candidates) {
        final available = await _tts.isLanguageAvailable(locale);
        final isSupported = available == true || available == 1;
        if (isSupported) {
          await _tts.setLanguage(locale);
          _activeTtsLocale = locale;
          return;
        }
      }
      await _tts.setLanguage(candidates.first);
      _activeTtsLocale = candidates.first;
    } on MissingPluginException {
      // Safe no-op in headless/test environments.
    } on PlatformException {
      // Safe no-op.
    }
  }

  @override
  Future<SpeakResult> speak(
    String text, {
    required String languageCode,
    String? fallbackText,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const SpeakResult(ok: false);
    }

    final resolvedFallback =
        (fallbackText != null && fallbackText.trim().isNotEmpty)
        ? fallbackText.trim()
        : trimmed;

    // On Android, prefer our native Kotlin TextToSpeech channel so engine
    // initialization and Bangla fallback are guaranteed reliable.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final response = await voiceChannel.invokeMapMethod<String, dynamic>(
          'speakNow',
          {
            'text': trimmed,
            'fallbackText': resolvedFallback,
            'languageCode': languageCode,
          },
        );
        if (response != null) {
          return SpeakResult(
            ok: response['ok'] == true,
            usedEnglishFallback: response['usedFallback'] == true,
          );
        }
      } on MissingPluginException {
        // Fall through to flutter_tts.
      } on PlatformException {
        // Fall through to flutter_tts.
      }
    }

    await _ensureFlutterTtsConfigured();
    await _selectFlutterTtsLanguage(languageCode);

    try {
      await _tts.stop();
      final res = await _tts.speak(trimmed);
      return SpeakResult(ok: res == 1 || res == true);
    } on MissingPluginException {
      return const SpeakResult(ok: false);
    } on PlatformException {
      return const SpeakResult(ok: false);
    }
  }

  @override
  Future<SpeakResult> speakMedicineDose({
    required Medicine medicine,
    required DoseSlot slot,
    required String languageCode,
    String? profileName,
  }) async {
    final primaryText = buildSpokenDoseText(
      medicine: medicine,
      slot: slot,
      languageCode: languageCode,
      profileName: profileName,
    );
    final englishFallback = buildSpokenDoseText(
      medicine: medicine,
      slot: slot,
      languageCode: 'en',
      profileName: profileName,
    );
    return speak(
      primaryText,
      languageCode: languageCode,
      fallbackText: englishFallback,
    );
  }

  @override
  Future<void> openSystemTtsSettings() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await voiceChannel.invokeMethod<void>('openTtsSettings');
      } on MissingPluginException {
        // Safe no-op.
      } on PlatformException {
        // Safe no-op.
      }
    }
  }

  @override
  Future<void> stop() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await voiceChannel.invokeMethod<void>('stopSpeaking');
      } on MissingPluginException {
        // Safe no-op.
      } on PlatformException {
        // Safe no-op.
      }
    }
    try {
      await _tts.stop();
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Safe no-op.
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
  }
}
