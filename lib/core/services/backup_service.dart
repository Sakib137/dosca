import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/reminder_defaults.dart';
import '../database/app_database.dart';
import 'notification_service.dart';
import 'settings_service.dart';

/// Thrown when a user selects an invalid or corrupted JSON backup file.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Validated in-memory representation of a local JSON backup file.
class BackupPayload {
  const BackupPayload({
    required this.schemaVersion,
    required this.exportedAt,
    required this.profiles,
    required this.medicines,
    required this.doseLogs,
  });

  final int schemaVersion;
  final String exportedAt;
  final List<Map<String, Object?>> profiles;
  final List<Map<String, Object?>> medicines;
  final List<Map<String, Object?>> doseLogs;
}

/// 1-tap offline JSON backup & restore service for the local SQLite database.
class BackupService {
  BackupService({
    required this._database,
    required this._notificationScheduler,
    Future<Directory> Function()? temporaryDirectoryProvider,
  }) : _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory;

  static const int backupSchemaVersion = 2;

  final MedicineStorage _database;
  final NotificationScheduler _notificationScheduler;
  final Future<Directory> Function() _temporaryDirectoryProvider;

  /// Exports all `profiles`, `medicines`, and `dose_logs` rows as a formatted
  /// JSON file saved to `<tempDir>/med_backup_YYYYMMDD.json` and returns its path.
  Future<String> exportBackupToTempFile({DateTime? exportedAt}) async {
    final now = exportedAt ?? DateTime.now();
    final tables = await _database.exportBackupTables();

    final payload = <String, Object?>{
      'schema_version': backupSchemaVersion,
      'exported_at': now.toIso8601String(),
      'profiles': tables.profiles,
      'medicines': tables.medicines,
      'dose_logs': tables.doseLogs,
    };

    final jsonString = const JsonEncoder.withIndent('  ').convert(payload);
    final tempDir = await _temporaryDirectoryProvider();
    final dateSlug = ReminderDefaults.formatDateKey(now).replaceAll('-', '');
    final filePath = p.join(tempDir.path, 'med_backup_$dateSlug.json');

    final file = File(filePath);
    await file.writeAsString(jsonString, flush: true);
    return file.path;
  }

  /// Reads and validates a backup JSON file from disk before prompting for confirmation.
  Future<BackupPayload> readAndValidateFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const BackupFormatException('Selected backup file could not be read.');
    }

    final rawContent = await file.readAsString();
    return parseAndValidateJson(rawContent);
  }

  /// Parses and validates raw JSON backup text, ensuring `profiles`, `medicines`,
  /// and `dose_logs` keys exist and have valid structures.
  BackupPayload parseAndValidateJson(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw const BackupFormatException(
        'Backup file is not valid JSON.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const BackupFormatException(
        'Backup file root must be a JSON object.',
      );
    }

    if (!decoded.containsKey('profiles') ||
        !decoded.containsKey('medicines') ||
        !decoded.containsKey('dose_logs')) {
      throw const BackupFormatException(
        'Backup file is missing required keys (profiles, medicines, dose_logs).',
      );
    }

    final profiles = _validateRowList(decoded['profiles'], 'profiles');
    final medicines = _validateRowList(decoded['medicines'], 'medicines');
    final doseLogs = _validateRowList(decoded['dose_logs'], 'dose_logs');

    // Light row-level sanity checks so corrupted files fail before clearing SQLite.
    for (final profile in profiles) {
      if (profile['name'] is! String ||
          (profile['name']! as String).trim().isEmpty) {
        throw const BackupFormatException(
          'A profile entry in the backup is missing a valid name.',
        );
      }
    }

    for (final medicine in medicines) {
      if (medicine['name'] is! String ||
          (medicine['name']! as String).trim().isEmpty ||
          medicine['start_date'] is! String) {
        throw const BackupFormatException(
          'A medicine entry in the backup is missing required fields (name, start_date).',
        );
      }
    }

    for (final log in doseLogs) {
      if (log['medicine_id'] is! int ||
          log['dose_date'] is! String ||
          log['slot'] is! String ||
          log['status'] is! String) {
        throw const BackupFormatException(
          'A dose_log entry in the backup is missing required fields.',
        );
      }
    }

    final rawSchema = decoded['schema_version'];
    final schemaVersion = rawSchema is int ? rawSchema : backupSchemaVersion;
    final exportedAt = decoded['exported_at'] is String
        ? decoded['exported_at'] as String
        : '';

    return BackupPayload(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      profiles: profiles,
      medicines: medicines,
      doseLogs: doseLogs,
    );
  }

  /// Atomically replaces all local SQLite tables with [payload] and reschedules
  /// all active local notifications using [settings].
  Future<void> restoreBackup({
    required BackupPayload payload,
    required AppSettings settings,
  }) async {
    final restoredSchedules = await _database.restoreBackupTables(
      profiles: payload.profiles,
      medicines: payload.medicines,
      doseLogs: payload.doseLogs,
      settings: settings,
    );

    await _notificationScheduler.cancelAllNotifications();
    if (restoredSchedules.isNotEmpty) {
      await _notificationScheduler.requestPermissions();
      for (final entry in restoredSchedules) {
        await _notificationScheduler.scheduleDailyDose(
          medicine: entry.medicine,
          schedule: entry.schedule,
          reminderMode: settings.reminderMode,
          languageCode: settings.languageCode,
        );
      }
    }
  }

  static List<Map<String, Object?>> _validateRowList(
    Object? raw,
    String fieldName,
  ) {
    if (raw is! List<dynamic>) {
      throw BackupFormatException('"$fieldName" must be a JSON list.');
    }

    final rows = <Map<String, Object?>>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) {
        throw BackupFormatException(
          'Every item in "$fieldName" must be a JSON object.',
        );
      }
      rows.add(Map<String, Object?>.from(item));
    }
    return rows;
  }
}
