import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/providers.dart';
import '../../../core/services/gemini_prescription_service.dart';
import '../../../data/models/extracted_medicine.dart';

final scanCropViewModelProvider =
    NotifierProvider.autoDispose<ScanCropViewModel, ScanCropState>(
      ScanCropViewModel.new,
    );

/// Immutable UI state for Screen 1 (Scan & Crop).
class ScanCropState {
  const ScanCropState({
    this.sourcePath,
    this.croppedPath,
    this.isCapturing = false,
    this.isExtracting = false,
    this.errorMessage,
    this.infoMessage,
  });

  final String? sourcePath;
  final String? croppedPath;
  final bool isCapturing;
  final bool isExtracting;
  final String? errorMessage;
  final String? infoMessage;

  bool get hasCroppedImage => croppedPath != null;
  bool get isBusy => isCapturing || isExtracting;

  ScanCropState copyWith({
    String? sourcePath,
    String? croppedPath,
    bool clearCroppedPath = false,
    bool? isCapturing,
    bool? isExtracting,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return ScanCropState(
      sourcePath: sourcePath ?? this.sourcePath,
      croppedPath: clearCroppedPath ? null : (croppedPath ?? this.croppedPath),
      isCapturing: isCapturing ?? this.isCapturing,
      isExtracting: isExtracting ?? this.isExtracting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

/// ViewModel for Screen 1 (Scan & Crop): enforces capture -> mandatory crop ->
/// Gemini JSON extraction.
class ScanCropViewModel extends Notifier<ScanCropState> {
  @override
  ScanCropState build() => const ScanCropState();

  Future<void> captureAndCrop({
    required ImageSource source,
    required Color toolbarColor,
    required Color toolbarWidgetColor,
  }) async {
    state = state.copyWith(
      isCapturing: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      final result = await ref
          .read(imageCaptureServiceProvider)
          .pickAndCrop(
            source: source,
            toolbarColor: toolbarColor,
            toolbarWidgetColor: toolbarWidgetColor,
          );

      if (result.sourcePath == null) {
        state = state.copyWith(isCapturing: false);
        return;
      }

      if (result.cancelledAtCrop || result.croppedPath == null) {
        state = state.copyWith(
          sourcePath: result.sourcePath,
          clearCroppedPath: true,
          isCapturing: false,
          infoMessage:
              'Cropping is required before scanning so personal info stays hidden. Tap "Crop Photo" to continue.',
        );
        return;
      }

      state = state.copyWith(
        sourcePath: result.sourcePath,
        croppedPath: result.croppedPath,
        isCapturing: false,
        clearError: true,
        clearInfo: true,
      );
    } catch (error) {
      state = state.copyWith(
        isCapturing: false,
        errorMessage: 'Could not open camera or cropper: $error',
      );
    }
  }

  /// Re-opens the mandatory cropper for the previously selected photo.
  Future<void> recropCurrentImage({
    required Color toolbarColor,
    required Color toolbarWidgetColor,
  }) async {
    final targetPath = state.sourcePath ?? state.croppedPath;
    if (targetPath == null) return;

    state = state.copyWith(
      isCapturing: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      final croppedPath = await ref
          .read(imageCaptureServiceProvider)
          .cropImage(
            sourcePath: targetPath,
            toolbarColor: toolbarColor,
            toolbarWidgetColor: toolbarWidgetColor,
          );

      if (croppedPath == null) {
        state = state.copyWith(isCapturing: false);
        return;
      }

      state = state.copyWith(
        croppedPath: croppedPath,
        isCapturing: false,
        clearError: true,
        clearInfo: true,
      );
    } catch (error) {
      state = state.copyWith(
        isCapturing: false,
        errorMessage: 'Could not crop image: $error',
      );
    }
  }

  /// Sends the mandatorily cropped image to Gemini (`gemini-3.8-flash`) and
  /// returns the parsed list of [ExtractedMedicine] drafts.
  Future<List<ExtractedMedicine>?> extractMedicines() async {
    final imagePath = state.croppedPath;
    if (imagePath == null) {
      state = state.copyWith(
        errorMessage: 'Please capture and crop the medicine list first.',
      );
      return null;
    }

    state = state.copyWith(
      isExtracting: true,
      clearError: true,
      clearInfo: true,
    );

    try {
      final medicines = await ref
          .read(geminiPrescriptionServiceProvider)
          .extractMedicinesFromImage(imagePath);

      state = state.copyWith(isExtracting: false);
      return medicines;
    } on PrescriptionExtractionException catch (error) {
      state = state.copyWith(
        isExtracting: false,
        errorMessage: error.message,
      );
      return null;
    } catch (error) {
      state = state.copyWith(
        isExtracting: false,
        errorMessage: 'Failed to analyze prescription: $error',
      );
      return null;
    }
  }
}
