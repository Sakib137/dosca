import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load GEMINI_API_KEY from .env (bundled as asset; fails softly if missing).
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Missing .env is surfaced cleanly when the user attempts an AI scan.
  }

  final notificationService = LocalNotificationService();
  await notificationService.initialize();

  runApp(
    ProviderScope(
      overrides: [
        notificationSchedulerProvider.overrideWithValue(notificationService),
      ],
      child: const DoscaApp(),
    ),
  );
}
