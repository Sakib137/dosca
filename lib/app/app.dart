import 'package:flutter/material.dart';

import '../features/splash/views/splash_screen.dart';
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
      home: const SplashScreen(),
    );
  }
}
