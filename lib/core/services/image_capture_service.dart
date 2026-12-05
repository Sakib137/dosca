import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Result returned from picking and mandatorily cropping a prescription image.
class PickCropResult {
  const PickCropResult({
    this.sourcePath,
    this.croppedPath,
    this.cancelledAtCrop = false,
  });

  final String? sourcePath;
  final String? croppedPath;
  final bool cancelledAtCrop;
}

/// Wraps `image_picker` and `image_cropper` to enforce the privacy-first
/// mandatory crop step before any prescription photo is sent to Gemini.
class ImageCaptureService {
  ImageCaptureService({
    ImagePicker? imagePicker,
    ImageCropper? imageCropper,
    Future<Directory> Function()? documentsDirectoryProvider,
  }) : _imagePicker = imagePicker ?? ImagePicker(),
       _imageCropper = imageCropper ?? ImageCropper(),
       _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final ImagePicker _imagePicker;
  final ImageCropper _imageCropper;
  final Future<Directory> Function() _documentsDirectoryProvider;

  /// Picks a pill/strip photo from Camera or Gallery and copies it into
  /// `<AppDocuments>/pill_images/` with a unique filename so only the local
  /// file path is stored in SQLite.
  Future<String?> pickAndSavePillImage({required ImageSource source}) async {
    final pickedFile = await _imagePicker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (pickedFile == null) return null;

    return savePillImageFile(pickedFile.path);
  }

  /// Copies an existing image file at [sourcePath] into
  /// `<AppDocuments>/pill_images/` with a unique filename and returns the saved path.
  Future<String> savePillImageFile(String sourcePath) async {
    final docsDir = await _documentsDirectoryProvider();
    final pillImagesDir = Directory(p.join(docsDir.path, 'pill_images'));
    if (!await pillImagesDir.exists()) {
      await pillImagesDir.create(recursive: true);
    }

    final rawExt = p.extension(sourcePath).toLowerCase();
    final ext = (rawExt.isEmpty || rawExt.length > 5) ? '.jpg' : rawExt;
    final uniqueName = 'pill_${DateTime.now().microsecondsSinceEpoch}$ext';
    final destinationPath = p.join(pillImagesDir.path, uniqueName);

    final copied = await File(sourcePath).copy(destinationPath);
    return copied.path;
  }

  /// Picks an image from Camera or Gallery and immediately opens the mandatory cropper.
  Future<PickCropResult> pickAndCrop({
    required ImageSource source,
    required Color toolbarColor,
    required Color toolbarWidgetColor,
  }) async {
    final pickedFile = await _imagePicker.pickImage(
      source: source,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 90,
    );

    if (pickedFile == null) {
      return const PickCropResult();
    }

    final croppedPath = await cropImage(
      sourcePath: pickedFile.path,
      toolbarColor: toolbarColor,
      toolbarWidgetColor: toolbarWidgetColor,
    );

    if (croppedPath == null) {
      return PickCropResult(
        sourcePath: pickedFile.path,
        cancelledAtCrop: true,
      );
    }

    return PickCropResult(
      sourcePath: pickedFile.path,
      croppedPath: croppedPath,
    );
  }

  /// Opens the native cropper UI for [sourcePath] so the user crops strictly
  /// to the medicine list and hides personal patient/doctor details.
  Future<String?> cropImage({
    required String sourcePath,
    required Color toolbarColor,
    required Color toolbarWidgetColor,
  }) async {
    final croppedFile = await _imageCropper.cropImage(
      sourcePath: sourcePath,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 90,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Medicine List Only',
          toolbarColor: toolbarColor,
          toolbarWidgetColor: toolbarWidgetColor,
          activeControlsWidgetColor: toolbarColor,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: 'Crop Medicine List Only',
          doneButtonTitle: 'Use Crop',
          cancelButtonTitle: 'Cancel',
          aspectRatioLockEnabled: false,
          resetAspectRatioEnabled: true,
        ),
      ],
    );

    return croppedFile?.path;
  }
}
