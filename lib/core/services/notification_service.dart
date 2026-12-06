import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../data/models/dose_slot.dart';
import '../../data/models/medicine.dart';
import '../constants/reminder_defaults.dart';
import 'settings_service.dart';
import 'voice_reminder_service.dart';

/// Abstraction over local notifications so repositories & ViewModels stay
/// unit-testable without invoking native platform channels.
abstract interface class NotificationScheduler {
  /// Emits notification payloads (`"<medicineId>:<slot>"`) when the user taps
  /// a reminder notification while the app is running or backgrounded.
  Stream<String> get onNotificationTap;

  /// Returns and clears the notification payload if the app was cold-started
  /// by tapping a reminder notification.
  String? consumeInitialLaunchPayload();

  Future<void> initialize();
  Future<bool> requestPermissions();
  Future<void> scheduleDailyDose({
    required Medicine medicine,
    required DoseSchedule schedule,
    ReminderMode reminderMode = ReminderMode.both,
    String languageCode = 'en',
    String? profileName,
  });
  Future<void> showLowStockAlert({
    required Medicine medicine,
    String? profileName,
  });
  Future<void> cancelNotification(int notificationId);
  Future<void> cancelNotifications(Iterable<int> notificationIds);
  Future<void> cancelAllNotifications();
}

/// Standard local-only notification scheduler using `flutter_local_notifications`
/// and `timezone`. Supports Message Only, Voice Only (Tap-to-Speak), and Both modes.
class LocalNotificationService implements NotificationScheduler {
  LocalNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String _channelId = 'dosca_daily_medicine_reminders';
  static const String _channelName = 'Medicine Reminders';
  static const String _channelDescription =
      'Daily local reminders for prescribed Morning, Afternoon, and Night doses.';

  static const String _lowStockChannelId = 'dosca_low_stock_alerts';
  static const String _lowStockChannelName = 'Low Stock & Refill Alerts';
  static const String _lowStockChannelDescription =
      'Immediate local alerts when a tracked medicine is running low.';

  final FlutterLocalNotificationsPlugin _plugin;
  final StreamController<String> _tapController =
      StreamController<String>.broadcast();
  bool _initialized = false;
  String? _initialLaunchPayload;

  @override
  Stream<String> get onNotificationTap => _tapController.stream;

  @override
  String? consumeInitialLaunchPayload() {
    final payload = _initialLaunchPayload;
    _initialLaunchPayload = null;
    return payload;
  }

  /// Parses a daily dose notification payload formatted as `"<medicineId>:<slot>"`.
  static ({int medicineId, DoseSlot slot})? parseDosePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    final parts = payload.split(':');
    if (parts.length != 2) return null;
    final medicineId = int.tryParse(parts[0]);
    if (medicineId == null) return null;
    final slotRaw = parts[1].trim().toLowerCase();
    if (slotRaw != 'morning' && slotRaw != 'afternoon' && slotRaw != 'night') {
      return null;
    }
    return (medicineId: medicineId, slot: DoseSlot.fromDbValue(slotRaw));
  }

  @override
  Future<void> initialize() async {
    if (_initialized) return;

    _configureLocalTimezone();

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    try {
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            _tapController.add(payload);
          }
        },
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp ?? false) {
        final payload = launchDetails?.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          _initialLaunchPayload = payload;
        }
      }
      _initialized = true;
    } on MissingPluginException {
      // Safe no-op in headless/test environments without native channels.
      _initialized = false;
    }
  }

  @override
  Future<bool> requestPermissions() async {
    if (!_initialized) {
      await initialize();
    }
    if (!_initialized) return false;

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await androidPlugin?.requestNotificationsPermission();
        return granted ?? true;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        final granted = await iosPlugin?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }

      if (defaultTargetPlatform == TargetPlatform.macOS) {
        final macPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >();
        final granted = await macPlugin?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
    } on MissingPluginException {
      return false;
    }

    return true;
  }

  @override
  Future<void> scheduleDailyDose({
    required Medicine medicine,
    required DoseSchedule schedule,
    ReminderMode reminderMode = ReminderMode.both,
    String languageCode = 'en',
    String? profileName,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    final isBangla = languageCode == 'bn';
    final displayName = medicine.spokenNameFor(languageCode);
    final mealNote = isBangla
        ? medicine.mealRelation.banglaLabel
        : medicine.mealRelation.label;
    final extraNote = medicine.notes.isNotEmpty ? ' • ${medicine.notes}' : '';

    // 1. Schedule or cancel automatic hands-free native Android voice alarm.
    if (reminderMode.isVoiceEnabled) {
      final spokenText = VoiceReminderService.buildSpokenDoseText(
        medicine: medicine,
        slot: schedule.slot,
        languageCode: languageCode,
        profileName: profileName,
      );
      final englishFallback = VoiceReminderService.buildSpokenDoseText(
        medicine: medicine,
        slot: schedule.slot,
        languageCode: 'en',
        profileName: profileName,
      );
      final voiceTitle = isBangla
          ? '${schedule.slot.banglaLabel} ওষুধের রিমাইন্ডার (${schedule.formattedTime})'
          : '${schedule.slot.label} Medicine (${schedule.formattedTime})';
      await _scheduleNativeVoiceAlarm(
        id: schedule.notificationId,
        hour: schedule.hour,
        minute: schedule.minute,
        text: spokenText,
        fallbackText: englishFallback,
        languageCode: languageCode,
        title: voiceTitle,
      );
    } else {
      await _cancelNativeVoiceAlarm(schedule.notificationId);
    }

    if (!_initialized) return;

    // 2. In Voice Only mode, skip text notification so only the automatic voice speaks.
    if (reminderMode == ReminderMode.voiceOnly) {
      try {
        await _plugin.cancel(id: schedule.notificationId);
      } on MissingPluginException {
        // Safe no-op in tests.
      }
      return;
    }

    final scheduledDate = nextInstanceOfTime(
      hour: schedule.hour,
      minute: schedule.minute,
    );

    final title = isBangla
        ? '${schedule.slot.banglaLabel} ওষুধ (${schedule.formattedTime})'
        : '${schedule.slot.label} Medicine (${schedule.formattedTime})';
    final body = '$displayName — $mealNote$extraNote';

    const notificationDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    try {
      await _plugin.zonedSchedule(
        id: schedule.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: '${medicine.id}:${schedule.slot.dbValue}',
      );
    } on PlatformException {
      // Android 14+ may deny exact alarms if the user has not enabled them;
      // fall back cleanly to inexact scheduling so saving never fails.
      await _plugin.zonedSchedule(
        id: schedule.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: '${medicine.id}:${schedule.slot.dbValue}',
      );
    } on MissingPluginException {
      // Safe no-op in tests.
    }
  }

  @override
  Future<void> showLowStockAlert({
    required Medicine medicine,
    String? profileName,
  }) async {
    if (!_initialized) {
      await initialize();
    }
    if (!_initialized) return;

    final medicineId = medicine.id ?? medicine.name.hashCode.abs();
    final notificationId = ReminderDefaults.lowStockNotificationIdFor(
      medicineId,
    );
    final remaining = medicine.stockCount;
    final unitWord = remaining == 1 ? 'tablet/unit' : 'tablets/units';
    final profilePrefix =
        (profileName != null &&
            profileName.trim().isNotEmpty &&
            profileName.trim() != 'Self')
        ? '${profileName.trim()}: '
        : '';

    const notificationDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        _lowStockChannelId,
        _lowStockChannelName,
        channelDescription: _lowStockChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    try {
      await _plugin.show(
        id: notificationId,
        title: 'Low Stock Alert',
        body:
            '$profilePrefix${medicine.name} is running low ($remaining $unitWord left). Time to refill.',
        notificationDetails: notificationDetails,
        payload: 'low_stock:$medicineId',
      );
    } on MissingPluginException {
      // Safe no-op in tests.
    }
  }

  @override
  Future<void> cancelNotification(int notificationId) async {
    await _cancelNativeVoiceAlarm(notificationId);
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: notificationId);
    } on MissingPluginException {
      // Safe no-op in tests.
    }
  }

  @override
  Future<void> cancelNotifications(Iterable<int> notificationIds) async {
    for (final id in notificationIds) {
      await cancelNotification(id);
    }
  }

  @override
  Future<void> cancelAllNotifications() async {
    await _cancelAllNativeVoiceAlarms();
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } on MissingPluginException {
      // Safe no-op in tests.
    }
  }

  Future<void> _scheduleNativeVoiceAlarm({
    required int id,
    required int hour,
    required int minute,
    required String text,
    required String fallbackText,
    required String languageCode,
    required String title,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await VoiceReminderService.voiceChannel.invokeMethod<bool>(
        'scheduleVoiceAlarm',
        {
          'id': id,
          'hour': hour,
          'minute': minute,
          'text': text,
          'fallbackText': fallbackText,
          'languageCode': languageCode,
          'title': title,
        },
      );
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Safe no-op.
    }
  }

  Future<void> _cancelNativeVoiceAlarm(int id) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await VoiceReminderService.voiceChannel.invokeMethod<bool>(
        'cancelVoiceAlarm',
        {'id': id},
      );
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Safe no-op.
    }
  }

  Future<void> _cancelAllNativeVoiceAlarms() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await VoiceReminderService.voiceChannel.invokeMethod<bool>(
        'cancelAllVoiceAlarms',
      );
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Safe no-op.
    }
  }

  /// Computes the next upcoming [tz.TZDateTime] matching [hour]:[minute] in `tz.local`.
  static tz.TZDateTime nextInstanceOfTime({
    required int hour,
    required int minute,
    tz.TZDateTime? nowOverride,
  }) {
    final now = nowOverride ?? tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  static void _configureLocalTimezone() {
    tzdata.initializeTimeZones();
    final deviceOffset = DateTime.now().timeZoneOffset;

    // Bangladesh Standard Time is UTC+06:00 with no DST.
    if (deviceOffset == const Duration(hours: 6)) {
      tz.setLocalLocation(tz.getLocation(ReminderDefaults.defaultTimezone));
      return;
    }

    final nowUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final location in tz.timeZoneDatabase.locations.values) {
      if (location.timeZone(nowUtcMs).offset == deviceOffset) {
        tz.setLocalLocation(location);
        return;
      }
    }

    tz.setLocalLocation(tz.getLocation(ReminderDefaults.defaultTimezone));
  }
}
