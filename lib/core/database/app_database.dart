import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../data/models/dose_log.dart';
import '../../data/models/dose_slot.dart';
import '../../data/models/medicine.dart';
import '../../data/models/profile.dart';
import '../constants/reminder_defaults.dart';
import '../services/settings_service.dart';

/// Storage contract for profiles, medicines, daily notification schedules, and dose logs.
abstract interface class MedicineStorage {
  Future<List<Profile>> getProfiles();

  Future<Profile> insertProfile(Profile profile);

  Future<void> updateProfileReminderTimes(Profile profile);

  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(
    List<Medicine> medicines, {
    List<Map<DoseSlot, ({int hour, int minute})>>? slotTimesPerMedicine,
  });

  Future<({Medicine medicine, DoseSchedule schedule})?> updateMedicineSlotTime({
    required int medicineId,
    required DoseSlot slot,
    required int hour,
    required int minute,
  });

  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  updateProfileActiveSlotTimes({
    required int profileId,
    required Map<DoseSlot, ({int hour, int minute})> timesBySlot,
  });

  /// Updates all profiles' default slot times and recomputes every active
  /// medicine's `dose_schedules` across all profiles using [settings]
  /// (applying `beforeMealOffsetMinutes` for `before_meal` medicines).
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  rescheduleAllActiveMedicines(AppSettings settings);

  /// Exports raw table rows for `profiles`, `medicines`, and `dose_logs`
  /// for local JSON backup.
  Future<
    ({
      List<Map<String, Object?>> profiles,
      List<Map<String, Object?>> medicines,
      List<Map<String, Object?>> doseLogs,
    })
  >
  exportBackupTables();

  /// Atomically replaces `profiles`, `medicines`, `dose_logs`, and regenerates
  /// `dose_schedules` for active restored medicines inside a single transaction.
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  restoreBackupTables({
    required List<Map<String, Object?>> profiles,
    required List<Map<String, Object?>> medicines,
    required List<Map<String, Object?>> doseLogs,
    required AppSettings settings,
  });

  Future<List<Medicine>> getActiveMedicines({int? profileId});

  Future<Medicine?> getMedicineById(int medicineId);

  Future<void> updateMedicine(Medicine medicine);

  /// Adjusts `stock_count` by [delta] (`-1` or `+1`), clamping at `0` using
  /// SQLite `MAX(0, stock_count + delta)`, and returns the updated [Medicine].
  Future<Medicine?> adjustMedicineStock(int medicineId, int delta);

  Future<Map<int, List<DoseSchedule>>> getSchedulesForMedicines(
    List<int> medicineIds,
  );

  Future<List<DoseLog>> getDoseLogsForDate(String doseDate, {int? profileId});

  Future<List<DoseLog>> getDoseLogsInRange({
    required String startDate,
    required String endDate,
    int? profileId,
  });

  Future<void> setDoseStatus({
    required int medicineId,
    required String doseDate,
    required DoseSlot slot,
    required DoseStatus status,
    DateTime? loggedAt,
  });

  Future<List<int>> deactivateMedicine(int medicineId);

  Future<List<int>> deactivateExpiredMedicines(DateTime referenceDate);

  Future<void> close();
}

/// Offline-first SQLite database helper storing family profiles, medicines,
/// notification schedules, and daily dose logs.
class AppDatabase implements MedicineStorage {
  AppDatabase({
    this._databaseFactory,
    this._customDatabasePath,
  });

  static const String _databaseName = 'dosca_reminders.db';
  static const int _databaseVersion = 4;

  static const String profilesTable = 'profiles';
  static const String medicinesTable = 'medicines';
  static const String schedulesTable = 'dose_schedules';
  static const String doseLogsTable = 'dose_logs';

  final DatabaseFactory? _databaseFactory;
  final String? _customDatabasePath;

  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) {
      return _db!;
    }
    _db = await _openDatabase();
    return _db!;
  }

  Future<Database> _openDatabase() async {
    final factory = _databaseFactory ?? databaseFactory;
    final String path;
    if (_customDatabasePath != null) {
      path = _customDatabasePath;
    } else {
      final databasesDir = await factory.getDatabasesPath();
      path = p.join(databasesDir, _databaseName);
    }

    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _databaseVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $profilesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        relation TEXT DEFAULT 'Self',
        morning_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.morningHour},
        morning_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.morningMinute},
        afternoon_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.afternoonHour},
        afternoon_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.afternoonMinute},
        night_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.nightHour},
        night_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.nightMinute}
      )
    ''');

    await db.execute('''
      INSERT OR IGNORE INTO $profilesTable (id, name, relation)
      VALUES (1, 'Self', 'Self')
    ''');

    await db.execute('''
      CREATE TABLE $medicinesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        profile_id INTEGER NOT NULL DEFAULT 1,
        name TEXT NOT NULL,
        bangla_name TEXT NOT NULL DEFAULT '',
        morning INTEGER NOT NULL DEFAULT 0 CHECK (morning IN (0, 1)),
        afternoon INTEGER NOT NULL DEFAULT 0 CHECK (afternoon IN (0, 1)),
        night INTEGER NOT NULL DEFAULT 0 CHECK (night IN (0, 1)),
        meal_relation TEXT NOT NULL DEFAULT 'anytime',
        duration_days INTEGER NOT NULL DEFAULT 0,
        start_date TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        pill_image_path TEXT,
        stock_count INTEGER DEFAULT 0,
        low_stock_threshold INTEGER DEFAULT 3,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
        created_at TEXT NOT NULL,
        FOREIGN KEY (profile_id) REFERENCES $profilesTable (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE $schedulesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        medicine_id INTEGER NOT NULL,
        slot TEXT NOT NULL CHECK (slot IN ('morning', 'afternoon', 'night')),
        hour INTEGER NOT NULL,
        minute INTEGER NOT NULL,
        notification_id INTEGER NOT NULL UNIQUE,
        FOREIGN KEY (medicine_id) REFERENCES $medicinesTable (id) ON DELETE CASCADE,
        UNIQUE (medicine_id, slot)
      )
    ''');

    await db.execute('''
      CREATE TABLE $doseLogsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        medicine_id INTEGER NOT NULL,
        dose_date TEXT NOT NULL,
        slot TEXT NOT NULL CHECK (slot IN ('morning', 'afternoon', 'night')),
        status TEXT NOT NULL CHECK (status IN ('taken', 'skipped')),
        logged_at TEXT NOT NULL,
        FOREIGN KEY (medicine_id) REFERENCES $medicinesTable (id) ON DELETE CASCADE,
        UNIQUE (medicine_id, dose_date, slot)
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_medicines_profile_id ON $medicinesTable (profile_id)',
    );
    await db.execute(
      'CREATE INDEX idx_schedules_medicine_id ON $schedulesTable (medicine_id)',
    );
    await db.execute(
      'CREATE INDEX idx_dose_logs_date ON $doseLogsTable (dose_date)',
    );
  }

  /// Safely upgrades existing v1 databases to v2 without losing any data.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS $profilesTable (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          relation TEXT DEFAULT 'Self'
        )
      ''');

      await db.execute('''
        INSERT OR IGNORE INTO $profilesTable (id, name, relation)
        VALUES (1, 'Self', 'Self')
      ''');

      final existingColumns = await _getTableColumns(db, medicinesTable);

      if (!existingColumns.contains('profile_id')) {
        await db.execute(
          'ALTER TABLE $medicinesTable ADD COLUMN profile_id INTEGER NOT NULL DEFAULT 1',
        );
      }
      if (!existingColumns.contains('pill_image_path')) {
        await db.execute(
          'ALTER TABLE $medicinesTable ADD COLUMN pill_image_path TEXT',
        );
      }
      if (!existingColumns.contains('stock_count')) {
        await db.execute(
          'ALTER TABLE $medicinesTable ADD COLUMN stock_count INTEGER DEFAULT 0',
        );
      }
      if (!existingColumns.contains('low_stock_threshold')) {
        await db.execute(
          'ALTER TABLE $medicinesTable ADD COLUMN low_stock_threshold INTEGER DEFAULT 3',
        );
      }

      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_medicines_profile_id ON $medicinesTable (profile_id)',
      );
    }

    if (oldVersion < 3) {
      final profileColumns = await _getTableColumns(db, profilesTable);
      if (!profileColumns.contains('morning_hour')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN morning_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.morningHour}',
        );
      }
      if (!profileColumns.contains('morning_minute')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN morning_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.morningMinute}',
        );
      }
      if (!profileColumns.contains('afternoon_hour')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN afternoon_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.afternoonHour}',
        );
      }
      if (!profileColumns.contains('afternoon_minute')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN afternoon_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.afternoonMinute}',
        );
      }
      if (!profileColumns.contains('night_hour')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN night_hour INTEGER NOT NULL DEFAULT ${ReminderDefaults.nightHour}',
        );
      }
      if (!profileColumns.contains('night_minute')) {
        await db.execute(
          'ALTER TABLE $profilesTable ADD COLUMN night_minute INTEGER NOT NULL DEFAULT ${ReminderDefaults.nightMinute}',
        );
      }
    }

    if (oldVersion < 4) {
      final medicineColumns = await _getTableColumns(db, medicinesTable);
      if (!medicineColumns.contains('bangla_name')) {
        await db.execute(
          "ALTER TABLE $medicinesTable ADD COLUMN bangla_name TEXT NOT NULL DEFAULT ''",
        );
      }
    }
  }

  Future<Set<String>> _getTableColumns(Database db, String tableName) async {
    final rows = await db.rawQuery('PRAGMA table_info($tableName)');
    return {
      for (final row in rows)
        if (row['name'] is String) row['name']! as String,
    };
  }

  @override
  Future<List<Profile>> getProfiles() async {
    final db = await database;
    final rows = await db.query(profilesTable, orderBy: 'id ASC');
    if (rows.isEmpty) {
      await db.execute('''
        INSERT OR IGNORE INTO $profilesTable (id, name, relation)
        VALUES (1, 'Self', 'Self')
      ''');
      return const [Profile(id: 1, name: 'Self', relation: 'Self')];
    }
    return rows.map(Profile.fromMap).toList();
  }

  @override
  Future<Profile> insertProfile(Profile profile) async {
    final db = await database;
    final id = await db.insert(profilesTable, profile.toMap());
    return profile.copyWith(id: id);
  }

  @override
  Future<void> updateProfileReminderTimes(Profile profile) async {
    final id = profile.id;
    if (id == null) return;
    final db = await database;
    await db.update(
      profilesTable,
      {
        'morning_hour': profile.morningHour,
        'morning_minute': profile.morningMinute,
        'afternoon_hour': profile.afternoonHour,
        'afternoon_minute': profile.afternoonMinute,
        'night_hour': profile.nightHour,
        'night_minute': profile.nightMinute,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Inserts a batch of medicines along with their daily [DoseSchedule]
  /// rows (using optional custom slot times per medicine) inside an atomic transaction.
  @override
  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(
    List<Medicine> medicines, {
    List<Map<DoseSlot, ({int hour, int minute})>>? slotTimesPerMedicine,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final results = <({Medicine medicine, List<DoseSchedule> schedules})>[];

      for (var i = 0; i < medicines.length; i++) {
        final medicine = medicines[i];
        final customTimes =
            (slotTimesPerMedicine != null && i < slotTimesPerMedicine.length)
            ? slotTimesPerMedicine[i]
            : const <DoseSlot, ({int hour, int minute})>{};

        final medicineId = await txn.insert(medicinesTable, medicine.toMap());
        final savedMedicine = medicine.copyWith(id: medicineId);
        final savedSchedules = <DoseSchedule>[];

        for (final slot in savedMedicine.activeSlots) {
          final slotTime = customTimes[slot];
          final schedule = DoseSchedule(
            medicineId: medicineId,
            slot: slot,
            hour: slotTime?.hour ?? slot.defaultHour,
            minute: slotTime?.minute ?? slot.defaultMinute,
            notificationId: ReminderDefaults.notificationIdFor(
              medicineId,
              slot,
            ),
          );
          final scheduleId = await txn.insert(schedulesTable, schedule.toMap());
          savedSchedules.add(
            DoseSchedule(
              id: scheduleId,
              medicineId: schedule.medicineId,
              slot: schedule.slot,
              hour: schedule.hour,
              minute: schedule.minute,
              notificationId: schedule.notificationId,
            ),
          );
        }

        results.add((medicine: savedMedicine, schedules: savedSchedules));
      }

      return results;
    });
  }

  @override
  Future<({Medicine medicine, DoseSchedule schedule})?> updateMedicineSlotTime({
    required int medicineId,
    required DoseSlot slot,
    required int hour,
    required int minute,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final medRows = await txn.query(
        medicinesTable,
        where: 'id = ?',
        whereArgs: [medicineId],
        limit: 1,
      );
      if (medRows.isEmpty) return null;
      final medicine = Medicine.fromMap(medRows.first);

      final updatedRows = await txn.update(
        schedulesTable,
        {'hour': hour, 'minute': minute},
        where: 'medicine_id = ? AND slot = ?',
        whereArgs: [medicineId, slot.dbValue],
      );

      if (updatedRows == 0) {
        final schedule = DoseSchedule(
          medicineId: medicineId,
          slot: slot,
          hour: hour,
          minute: minute,
          notificationId: ReminderDefaults.notificationIdFor(medicineId, slot),
        );
        final id = await txn.insert(
          schedulesTable,
          schedule.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return (
          medicine: medicine,
          schedule: DoseSchedule(
            id: id,
            medicineId: schedule.medicineId,
            slot: schedule.slot,
            hour: schedule.hour,
            minute: schedule.minute,
            notificationId: schedule.notificationId,
          ),
        );
      }

      final scheduleRows = await txn.query(
        schedulesTable,
        where: 'medicine_id = ? AND slot = ?',
        whereArgs: [medicineId, slot.dbValue],
        limit: 1,
      );
      if (scheduleRows.isEmpty) return null;
      return (
        medicine: medicine,
        schedule: DoseSchedule.fromMap(scheduleRows.first),
      );
    });
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  updateProfileActiveSlotTimes({
    required int profileId,
    required Map<DoseSlot, ({int hour, int minute})> timesBySlot,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final medRows = await txn.query(
        medicinesTable,
        where: 'is_active = 1 AND profile_id = ?',
        whereArgs: [profileId],
      );
      if (medRows.isEmpty) return const [];

      final medicinesById = <int, Medicine>{};
      for (final row in medRows) {
        final med = Medicine.fromMap(row);
        if (med.id != null) {
          medicinesById[med.id!] = med;
        }
      }
      if (medicinesById.isEmpty) return const [];

      final ids = medicinesById.keys.toList();
      final placeholders = List.filled(ids.length, '?').join(', ');

      for (final entry in timesBySlot.entries) {
        await txn.update(
          schedulesTable,
          {'hour': entry.value.hour, 'minute': entry.value.minute},
          where: 'medicine_id IN ($placeholders) AND slot = ?',
          whereArgs: [...ids, entry.key.dbValue],
        );
      }

      final updatedScheduleRows = await txn.query(
        schedulesTable,
        where: 'medicine_id IN ($placeholders)',
        whereArgs: ids,
      );

      final results = <({Medicine medicine, DoseSchedule schedule})>[];
      for (final row in updatedScheduleRows) {
        final schedule = DoseSchedule.fromMap(row);
        final medicine = medicinesById[schedule.medicineId];
        if (medicine != null && timesBySlot.containsKey(schedule.slot)) {
          results.add((medicine: medicine, schedule: schedule));
        }
      }
      return results;
    });
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  rescheduleAllActiveMedicines(AppSettings settings) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.update(profilesTable, {
        'morning_hour': settings.morningHour,
        'morning_minute': settings.morningMinute,
        'afternoon_hour': settings.afternoonHour,
        'afternoon_minute': settings.afternoonMinute,
        'night_hour': settings.nightHour,
        'night_minute': settings.nightMinute,
      });

      final activeMedRows = await txn.query(
        medicinesTable,
        where: 'is_active = 1',
      );
      if (activeMedRows.isEmpty) return const [];

      final results = <({Medicine medicine, DoseSchedule schedule})>[];
      for (final row in activeMedRows) {
        final medicine = Medicine.fromMap(row);
        final medicineId = medicine.id;
        if (medicineId == null) continue;

        for (final slot in medicine.activeSlots) {
          final alarmTime = settings.effectiveAlarmTime(
            slot: slot,
            mealRelation: medicine.mealRelation,
          );
          final notificationId = ReminderDefaults.notificationIdFor(
            medicineId,
            slot,
          );

          final updated = await txn.update(
            schedulesTable,
            {'hour': alarmTime.hour, 'minute': alarmTime.minute},
            where: 'medicine_id = ? AND slot = ?',
            whereArgs: [medicineId, slot.dbValue],
          );

          if (updated == 0) {
            final schedule = DoseSchedule(
              medicineId: medicineId,
              slot: slot,
              hour: alarmTime.hour,
              minute: alarmTime.minute,
              notificationId: notificationId,
            );
            final id = await txn.insert(
              schedulesTable,
              schedule.toMap(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            results.add((
              medicine: medicine,
              schedule: DoseSchedule(
                id: id,
                medicineId: medicineId,
                slot: slot,
                hour: alarmTime.hour,
                minute: alarmTime.minute,
                notificationId: notificationId,
              ),
            ));
          } else {
            final scheduleRows = await txn.query(
              schedulesTable,
              where: 'medicine_id = ? AND slot = ?',
              whereArgs: [medicineId, slot.dbValue],
              limit: 1,
            );
            if (scheduleRows.isNotEmpty) {
              results.add((
                medicine: medicine,
                schedule: DoseSchedule.fromMap(scheduleRows.first),
              ));
            }
          }
        }
      }

      return results;
    });
  }

  @override
  Future<
    ({
      List<Map<String, Object?>> profiles,
      List<Map<String, Object?>> medicines,
      List<Map<String, Object?>> doseLogs,
    })
  >
  exportBackupTables() async {
    final db = await database;
    final profiles = await db.query(profilesTable, orderBy: 'id ASC');
    final medicines = await db.query(medicinesTable, orderBy: 'id ASC');
    final doseLogs = await db.query(doseLogsTable, orderBy: 'id ASC');
    return (
      profiles: profiles.map((row) => Map<String, Object?>.from(row)).toList(),
      medicines: medicines
          .map((row) => Map<String, Object?>.from(row))
          .toList(),
      doseLogs: doseLogs.map((row) => Map<String, Object?>.from(row)).toList(),
    );
  }

  @override
  Future<List<({Medicine medicine, DoseSchedule schedule})>>
  restoreBackupTables({
    required List<Map<String, Object?>> profiles,
    required List<Map<String, Object?>> medicines,
    required List<Map<String, Object?>> doseLogs,
    required AppSettings settings,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      // Clear tables in foreign-key-safe order.
      await txn.delete(doseLogsTable);
      await txn.delete(schedulesTable);
      await txn.delete(medicinesTable);
      await txn.delete(profilesTable);

      final insertedProfileIds = <int>{};
      if (profiles.isEmpty) {
        const defaultProfile = Profile(id: 1, name: 'Self', relation: 'Self');
        await txn.insert(profilesTable, defaultProfile.toMap());
        insertedProfileIds.add(1);
      } else {
        for (final rawProfile in profiles) {
          final parsed = Profile.fromMap(rawProfile);
          final id = await txn.insert(
            profilesTable,
            parsed.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          insertedProfileIds.add(id);
        }
      }

      final fallbackProfileId = insertedProfileIds.contains(1)
          ? 1
          : insertedProfileIds.first;

      final insertedMedicineIds = <int>{};
      final activeSchedules = <({Medicine medicine, DoseSchedule schedule})>[];

      for (final rawMed in medicines) {
        final parsed = Medicine.fromMap(rawMed);
        final safeProfileId = insertedProfileIds.contains(parsed.profileId)
            ? parsed.profileId
            : fallbackProfileId;
        final normalizedMed = parsed.copyWith(profileId: safeProfileId);

        final medId = await txn.insert(
          medicinesTable,
          normalizedMed.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        insertedMedicineIds.add(medId);

        final savedMed = normalizedMed.copyWith(id: medId);
        if (savedMed.isActive) {
          for (final slot in savedMed.activeSlots) {
            final alarmTime = settings.effectiveAlarmTime(
              slot: slot,
              mealRelation: savedMed.mealRelation,
            );
            final schedule = DoseSchedule(
              medicineId: medId,
              slot: slot,
              hour: alarmTime.hour,
              minute: alarmTime.minute,
              notificationId: ReminderDefaults.notificationIdFor(medId, slot),
            );
            final scheduleId = await txn.insert(
              schedulesTable,
              schedule.toMap(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            activeSchedules.add((
              medicine: savedMed,
              schedule: DoseSchedule(
                id: scheduleId,
                medicineId: medId,
                slot: slot,
                hour: alarmTime.hour,
                minute: alarmTime.minute,
                notificationId: schedule.notificationId,
              ),
            ));
          }
        }
      }

      for (final rawLog in doseLogs) {
        final medId = rawLog['medicine_id'];
        if (medId is! int || !insertedMedicineIds.contains(medId)) {
          continue;
        }
        final parsedLog = DoseLog.fromMap(rawLog);
        if (parsedLog.status == DoseStatus.pending) continue;
        await txn.insert(
          doseLogsTable,
          parsedLog.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      return activeSchedules;
    });
  }

  /// Returns active medicines (optionally scoped to [profileId]) ordered from newest to oldest.
  @override
  Future<List<Medicine>> getActiveMedicines({int? profileId}) async {
    final db = await database;
    final where = profileId == null
        ? 'is_active = ?'
        : 'is_active = ? AND profile_id = ?';
    final whereArgs = profileId == null ? const [1] : [1, profileId];
    final rows = await db.query(
      medicinesTable,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(Medicine.fromMap).toList();
  }

  @override
  Future<Medicine?> getMedicineById(int medicineId) async {
    final db = await database;
    final rows = await db.query(
      medicinesTable,
      where: 'id = ?',
      whereArgs: [medicineId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Medicine.fromMap(rows.first);
  }

  @override
  Future<void> updateMedicine(Medicine medicine) async {
    final id = medicine.id;
    if (id == null) return;
    final db = await database;
    await db.update(
      medicinesTable,
      {
        'name': medicine.name.trim(),
        'bangla_name': medicine.banglaName.trim(),
        'pill_image_path': medicine.pillImagePath,
        'stock_count': medicine.stockCount < 0 ? 0 : medicine.stockCount,
        'low_stock_threshold': medicine.lowStockThreshold < 1
            ? ReminderDefaults.defaultLowStockThreshold
            : medicine.lowStockThreshold,
        'notes': medicine.notes.trim(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<Medicine?> adjustMedicineStock(int medicineId, int delta) async {
    final db = await database;
    if (delta < 0) {
      await db.rawUpdate(
        '''
        UPDATE $medicinesTable
        SET stock_count = MAX(0, COALESCE(stock_count, 0) + ?)
        WHERE id = ? AND COALESCE(stock_count, 0) > 0
        ''',
        [delta, medicineId],
      );
    } else if (delta > 0) {
      await db.rawUpdate(
        '''
        UPDATE $medicinesTable
        SET stock_count = MAX(0, COALESCE(stock_count, 0) + ?)
        WHERE id = ?
        ''',
        [delta, medicineId],
      );
    }
    return getMedicineById(medicineId);
  }

  /// Returns all schedules grouped by `medicineId`.
  @override
  Future<Map<int, List<DoseSchedule>>> getSchedulesForMedicines(
    List<int> medicineIds,
  ) async {
    if (medicineIds.isEmpty) return const {};
    final db = await database;
    final placeholders = List.filled(medicineIds.length, '?').join(', ');
    final rows = await db.query(
      schedulesTable,
      where: 'medicine_id IN ($placeholders)',
      whereArgs: medicineIds,
    );

    final grouped = <int, List<DoseSchedule>>{};
    for (final row in rows) {
      final schedule = DoseSchedule.fromMap(row);
      grouped.putIfAbsent(schedule.medicineId, () => []).add(schedule);
    }
    return grouped;
  }

  /// Returns persisted dose logs for a given local date key (`YYYY-MM-DD`),
  /// optionally filtered to a single family [profileId].
  @override
  Future<List<DoseLog>> getDoseLogsForDate(
    String doseDate, {
    int? profileId,
  }) async {
    final db = await database;
    if (profileId == null) {
      final rows = await db.query(
        doseLogsTable,
        where: 'dose_date = ?',
        whereArgs: [doseDate],
      );
      return rows.map(DoseLog.fromMap).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT dl.*
      FROM $doseLogsTable dl
      INNER JOIN $medicinesTable m ON m.id = dl.medicine_id
      WHERE dl.dose_date = ? AND m.profile_id = ?
      ''',
      [doseDate, profileId],
    );
    return rows.map(DoseLog.fromMap).toList();
  }

  /// Returns persisted dose logs across an inclusive `[startDate, endDate]`
  /// range (`YYYY-MM-DD`), optionally scoped to [profileId].
  @override
  Future<List<DoseLog>> getDoseLogsInRange({
    required String startDate,
    required String endDate,
    int? profileId,
  }) async {
    final db = await database;
    if (profileId == null) {
      final rows = await db.query(
        doseLogsTable,
        where: 'dose_date >= ? AND dose_date <= ?',
        whereArgs: [startDate, endDate],
      );
      return rows.map(DoseLog.fromMap).toList();
    }

    final rows = await db.rawQuery(
      '''
      SELECT dl.*
      FROM $doseLogsTable dl
      INNER JOIN $medicinesTable m ON m.id = dl.medicine_id
      WHERE dl.dose_date >= ? AND dl.dose_date <= ? AND m.profile_id = ?
      ''',
      [startDate, endDate, profileId],
    );
    return rows.map(DoseLog.fromMap).toList();
  }

  /// Persists or clears (`DoseStatus.pending`) a user's Taken/Skipped state for
  /// a given `(medicineId, doseDate, slot)`.
  @override
  Future<void> setDoseStatus({
    required int medicineId,
    required String doseDate,
    required DoseSlot slot,
    required DoseStatus status,
    DateTime? loggedAt,
  }) async {
    final db = await database;

    if (status == DoseStatus.pending) {
      await db.delete(
        doseLogsTable,
        where: 'medicine_id = ? AND dose_date = ? AND slot = ?',
        whereArgs: [medicineId, doseDate, slot.dbValue],
      );
      return;
    }

    final log = DoseLog(
      medicineId: medicineId,
      doseDate: doseDate,
      slot: slot,
      status: status,
      loggedAt: loggedAt ?? DateTime.now(),
    );

    await db.insert(
      doseLogsTable,
      log.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Soft-deactivates a medicine and returns its scheduled notification IDs
  /// so the caller can cancel them cleanly.
  @override
  Future<List<int>> deactivateMedicine(int medicineId) async {
    final db = await database;
    return db.transaction((txn) async {
      final scheduleRows = await txn.query(
        schedulesTable,
        columns: const ['notification_id'],
        where: 'medicine_id = ?',
        whereArgs: [medicineId],
      );
      final notificationIds = scheduleRows
          .map((row) => row['notification_id'] as int)
          .toList();

      await txn.update(
        medicinesTable,
        const {'is_active': 0},
        where: 'id = ?',
        whereArgs: [medicineId],
      );
      return notificationIds;
    });
  }

  /// Deactivates any finite-duration medicine whose course ended strictly before
  /// [referenceDate], returning all notification IDs that should be cancelled.
  @override
  Future<List<int>> deactivateExpiredMedicines(DateTime referenceDate) async {
    final activeMedicines = await getActiveMedicines();
    final expiredIds = <int>[];
    for (final medicine in activeMedicines) {
      if (medicine.id != null && medicine.isExpiredBefore(referenceDate)) {
        expiredIds.add(medicine.id!);
      }
    }
    if (expiredIds.isEmpty) return const [];

    final cancelledNotificationIds = <int>[];
    for (final medicineId in expiredIds) {
      final ids = await deactivateMedicine(medicineId);
      cancelledNotificationIds.addAll(ids);
    }
    return cancelledNotificationIds;
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
