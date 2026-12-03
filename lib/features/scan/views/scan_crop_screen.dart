import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../review/view_models/review_confirm_view_model.dart';
import '../../review/views/review_confirm_screen.dart';
import '../view_models/scan_crop_view_model.dart';

/// Screen 1: Scan & Crop Screen.
/// Captures a prescription from Camera or Gallery, enforces a mandatory crop
/// step to hide personal info, and sends the cropped image to Gemini API.
class ScanCropScreen extends ConsumerWidget {
  const ScanCropScreen({super.key});

  static const String cropHelperText =
      'Crop to show only the medicine list (hide personal info).';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(scanCropViewModelProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Prescription'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Privacy & cropping helper banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFCCFBF1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF99F6E4)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.crop_free,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy First',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: const Color(0xFF115E59),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cropHelperText,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: const Color(0xFF134E4A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Camera / Gallery action buttons
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: state.isBusy
                        ? null
                        : () => _pickAndCrop(
                            context,
                            ref,
                            ImageSource.camera,
                          ),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Camera'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: state.isBusy
                        ? null
                        : () => _pickAndCrop(
                            context,
                            ref,
                            ImageSource.gallery,
                          ),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Gallery'),
                  ),
                ),
              ],
            ),

            if (state.infoMessage != null) ...[
              const SizedBox(height: 14),
              _MessageBanner(
                icon: Icons.info_outline,
                backgroundColor: const Color(0xFFFFFBEB),
                borderColor: const Color(0xFFFCD34D),
                textColor: const Color(0xFF92400E),
                message: state.infoMessage!,
                actionLabel: state.sourcePath != null ? 'Crop Photo' : null,
                onAction: state.sourcePath != null && !state.isBusy
                    ? () => _recrop(context, ref)
                    : null,
              ),
            ],

            if (state.errorMessage != null) ...[
              const SizedBox(height: 14),
              _MessageBanner(
                icon: Icons.error_outline,
                backgroundColor: const Color(0xFFFEF2F2),
                borderColor: const Color(0xFFFCA5A5),
                textColor: const Color(0xFF991B1B),
                message: state.errorMessage!,
              ),
            ],

            const SizedBox(height: 18),

            // Cropped prescription preview or guided empty placeholder
            if (state.hasCroppedImage) ...[
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Cropped Medicine List',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: state.isBusy
                                ? null
                                : () => _recrop(context, ref),
                            icon: const Icon(Icons.crop, size: 18),
                            label: const Text('Re-crop'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 340),
                      child: Container(
                        color: const Color(0xFF0F172A),
                        child: Image.file(
                          File(state.croppedPath!),
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (state.isExtracting)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 14),
                        Text(
                          'Reading prescription...',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Extracting English, Bangla, and handwritten doses.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              else
                FilledButton.icon(
                  onPressed: state.isBusy
                      ? null
                      : () => _extractAndReview(context, ref),
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: const Text('Extract Medicines'),
                ),
            ] else
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 36,
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 52,
                        color: theme.colorScheme.primary.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Capture or pick a prescription',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'After choosing a photo, the crop tool will open automatically. Keep only the medicine list inside the frame.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndCrop(
    BuildContext context,
    WidgetRef ref,
    ImageSource source,
  ) async {
    final colorScheme = Theme.of(context).colorScheme;
    await ref
        .read(scanCropViewModelProvider.notifier)
        .captureAndCrop(
          source: source,
          toolbarColor: colorScheme.primary,
          toolbarWidgetColor: colorScheme.onPrimary,
        );
  }

  Future<void> _recrop(BuildContext context, WidgetRef ref) async {
    final colorScheme = Theme.of(context).colorScheme;
    await ref
        .read(scanCropViewModelProvider.notifier)
        .recropCurrentImage(
          toolbarColor: colorScheme.primary,
          toolbarWidgetColor: colorScheme.onPrimary,
        );
  }

  Future<void> _extractAndReview(BuildContext context, WidgetRef ref) async {
    final croppedPath = ref.read(scanCropViewModelProvider).croppedPath;
    final medicines = await ref
        .read(scanCropViewModelProvider.notifier)
        .extractMedicines();

    if (medicines == null || !context.mounted) return;

    ref
        .read(reviewConfirmViewModelProvider.notifier)
        .loadDrafts(medicines, croppedImagePath: croppedPath);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ReviewConfirmScreen(),
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.icon,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: textColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: TextStyle(color: textColor, fontSize: 13.5),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(actionLabel!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
