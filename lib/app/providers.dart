import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/app_database.dart';
import '../core/services/gemini_prescription_service.dart';
import '../core/services/image_capture_service.dart';
import '../core/services/notification_service.dart';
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

final medicineRepositoryProvider = Provider<MedicineRepository>((ref) {
  return MedicineRepository(
    database: ref.watch(appDatabaseProvider),
    notificationScheduler: ref.watch(notificationSchedulerProvider),
  );
});
