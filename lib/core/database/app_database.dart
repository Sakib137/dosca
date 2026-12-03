import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../data/models/dose_log.dart';
import '../../data/models/dose_slot.dart';
import '../../data/models/medicine.dart';
import '../constants/reminder_defaults.dart';

/// Storage contract for medicines, daily notification schedules, and dose logs.
abstract interface class MedicineStorage {
  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(List<Medicine> medicines);

  Future<List<Medicine>> getActiveMedicines();

  Future<Map<int, List<DoseSchedule>>> getSchedulesForMedicines(
    List<int> medicineIds,
  );

  Future<List<DoseLog>> getDoseLogsForDate(String doseDate);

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

/// Offline-first SQLite database helper storing medicines, notification schedules,
/// and daily dose logs.
class AppDatabase implements MedicineStorage {
  AppDatabase({
    this._databaseFactory,
    this._customDatabasePath,
  });

  static const String _databaseName = 'dosca_reminders.db';
  static const int _databaseVersion = 1;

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
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $medicinesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        morning INTEGER NOT NULL DEFAULT 0 CHECK (morning IN (0, 1)),
        afternoon INTEGER NOT NULL DEFAULT 0 CHECK (afternoon IN (0, 1)),
        night INTEGER NOT NULL DEFAULT 0 CHECK (night IN (0, 1)),
        meal_relation TEXT NOT NULL DEFAULT 'anytime',
        duration_days INTEGER NOT NULL DEFAULT 0,
        start_date TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
        created_at TEXT NOT NULL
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
      'CREATE INDEX idx_schedules_medicine_id ON $schedulesTable (medicine_id)',
    );
    await db.execute(
      'CREATE INDEX idx_dose_logs_date ON $doseLogsTable (dose_date)',
    );
  }

  /// Inserts a batch of medicines along with their default daily [DoseSchedule]
  /// rows inside a single atomic transaction.
  @override
  Future<List<({Medicine medicine, List<DoseSchedule> schedules})>>
  insertMedicinesWithSchedules(List<Medicine> medicines) async {
    final db = await database;
    return db.transaction((txn) async {
      final results = <({Medicine medicine, List<DoseSchedule> schedules})>[];

      for (final medicine in medicines) {
        final medicineId = await txn.insert(medicinesTable, medicine.toMap());
        final savedMedicine = medicine.copyWith(id: medicineId);
        final savedSchedules = <DoseSchedule>[];

        for (final slot in savedMedicine.activeSlots) {
          final schedule = DoseSchedule(
            medicineId: medicineId,
            slot: slot,
            hour: slot.defaultHour,
            minute: slot.defaultMinute,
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

  /// Returns all active medicines ordered from newest to oldest.
  @override
  Future<List<Medicine>> getActiveMedicines() async {
    final db = await database;
    final rows = await db.query(
      medicinesTable,
      where: 'is_active = ?',
      whereArgs: const [1],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(Medicine.fromMap).toList();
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

  /// Returns all persisted dose logs for a given local date key (`YYYY-MM-DD`).
  @override
  Future<List<DoseLog>> getDoseLogsForDate(String doseDate) async {
    final db = await database;
    final rows = await db.query(
      doseLogsTable,
      where: 'dose_date = ?',
      whereArgs: [doseDate],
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
