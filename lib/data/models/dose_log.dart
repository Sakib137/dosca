import 'dose_slot.dart';

/// User adherence status for a single daily dose.
enum DoseStatus {
  pending('pending'),
  taken('taken'),
  skipped('skipped');

  const DoseStatus(this.dbValue);

  final String dbValue;

  static DoseStatus fromDbValue(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'taken' => DoseStatus.taken,
      'skipped' => DoseStatus.skipped,
      _ => DoseStatus.pending,
    };
  }
}

/// Persisted daily dose record stored in SQLite (`dose_logs` table).
class DoseLog {
  const DoseLog({
    this.id,
    required this.medicineId,
    required this.doseDate,
    required this.slot,
    required this.status,
    required this.loggedAt,
  });

  final int? id;
  final int medicineId;

  /// Local calendar date formatted as `YYYY-MM-DD`.
  final String doseDate;
  final DoseSlot slot;
  final DoseStatus status;
  final DateTime loggedAt;

  factory DoseLog.fromMap(Map<String, Object?> map) {
    return DoseLog(
      id: map['id'] as int?,
      medicineId: map['medicine_id'] as int,
      doseDate: map['dose_date'] as String,
      slot: DoseSlot.fromDbValue(map['slot'] as String),
      status: DoseStatus.fromDbValue(map['status'] as String?),
      loggedAt:
          DateTime.tryParse(map['logged_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'medicine_id': medicineId,
      'dose_date': doseDate,
      'slot': slot.dbValue,
      'status': status.dbValue,
      'logged_at': loggedAt.toIso8601String(),
    };
  }
}
