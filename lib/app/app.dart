import 'package:flutter/material.dart';

import '../features/reminders/views/today_reminders_screen.dart';
import 'theme/app_theme.dart';

/// Root widget for Dosca — offline-first Prescription-to-Reminder Scanner.
class DoscaApp extends StatelessWidget {
  const DoscaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dosca',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const TodayRemindersScreen(),
    );
  }
}
