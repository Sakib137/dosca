import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../data/models/extracted_medicine.dart';

/// Domain exception thrown when prescription extraction fails.
class PrescriptionExtractionException implements Exception {
  const PrescriptionExtractionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Calls the Gemini API (`gemini-3.8-flash` by default) via REST to parse
/// cropped prescription images (English, Bangla, or handwritten) into strict JSON.
class GeminiPrescriptionService {
  GeminiPrescriptionService({
    http.Client? httpClient,
    this._apiKeyOverride,
    this._modelOverride,
  }) : _httpClient = httpClient ?? http.Client();

  static const String defaultModel = 'gemini-3.8-flash';
  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';
  static const Duration _requestTimeout = Duration(seconds: 45);

  static const String systemPrompt = '''
You are a careful medical prescription extraction assistant designed for families in Bangladesh.
Your job is to read printed or handwritten prescriptions written in English, Bangla (বাংলা), or mixed English-Bangla and extract ONLY the prescribed medicines into strict JSON.

CRITICAL RULES:
1. Extract only medicines/tablets/capsules/syrups/inhalers/drops. Ignore doctor info, patient personal details, age, vitals, diagnosis, clinical advice, and lab tests/investigations.
2. Include the medicine brand/generic name and strength when readable (e.g., "Napa Extra 500mg", "Sergel 20mg", "Monas 10mg").
   Also provide a natural phonetic Bangla transliteration in "bangla_name" so Bangla text-to-speech pronounces English brand names clearly (e.g., "Napa Extra 500mg" => "নাপা এক্সট্রা ৫০০ মিলিগ্রাম", "Sergel 20mg" => "সার্জেল ২০ মিলিগ্রাম", "Monas 10mg" => "মোনাস ১০ মিলিগ্রাম").
3. Decode Bangladesh dosage shorthand accurately into morning / afternoon / night (each strictly 0 or 1):
   - "1+0+1", "১+০+১", "1-0-1", "BD", "BID", "সকালে ও রাতে" => morning: 1, afternoon: 0, night: 1
   - "1+1+1", "১+১+১", "TDS", "TID", "৩ বেলা" => morning: 1, afternoon: 1, night: 1
   - "0+0+1", "০+০+১", "HS", "রাতে", "ঘুমানোর আগে" => morning: 0, afternoon: 0, night: 1
   - "1+0+0", "১+০+০", "OD", "সকালে" => morning: 1, afternoon: 0, night: 0
   - "0+1+0", "০+১+০", "দুপুরে" => morning: 0, afternoon: 1, night: 0
   - If a dose says "1/2" or "2" tablets for a slot, still set that slot to 1 and mention the exact tablet/teaspoon quantity in "notes" (e.g., "2 tablets per dose", "2 tsp").
   - If frequency is "1+1+1+1" (QID) or "SOS" (as needed), set the closest slots (or 0+0+0 for pure SOS), set confidence to "low", and write the exact instruction in "notes".
4. Decode meal_relation accurately:
   - "খাবার আগে", "খাওয়ার আগে", "খালি পেটে", "AC", "before meal", "30 min before meal" => "before_meal"
   - "খাবার পরে", "খাওয়ার পরে", "ভরা পেটে", "PC", "after meal", "with food" => "after_meal"
   - Unspecified or "যেকোনো সময়" => "anytime"
5. Decode duration_days as an integer:
   - "৭ দিন" / "7d" / "7 days" => 7
   - "২ সপ্তাহ" / "2 weeks" => 14
   - "১ মাস" / "1 month" => 30
   - "চলবে", "Continue", "Cont.", "Regular", or ongoing chronic medicine => 0, and include "Ongoing (চলবে)" in "notes".
   - If duration is completely missing and not marked ongoing, default to 7 and set confidence to "low".
6. SAFETY & CONFIDENCE:
   - Set "confidence" to "low" whenever handwriting is difficult, blurry, cut off, smudged, or you have ANY uncertainty about the medicine name, dosage pattern, meal timing, or duration.
   - When "confidence" is "low", explain briefly in "notes" what the family should double-check against the original prescription.
   - Never fabricate medicines that are not visible in the image. If no medicines can be read, return {"medicines": []}.
''';

  static const Map<String, Object> _responseSchema = {
    'type': 'OBJECT',
    'properties': {
      'medicines': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'name': {
              'type': 'STRING',
              'description': 'Medicine name with strength if visible.',
            },
            'bangla_name': {
              'type': 'STRING',
              'description':
                  'Natural phonetic Bangla transliteration of the medicine name and strength for Bangla TTS (e.g., "নাপা এক্সট্রা ৫০০ মিলিগ্রাম").',
            },
            'morning': {
              'type': 'INTEGER',
              'description': '1 if taken in the morning, otherwise 0.',
            },
            'afternoon': {
              'type': 'INTEGER',
              'description': '1 if taken in the afternoon, otherwise 0.',
            },
            'night': {
              'type': 'INTEGER',
              'description': '1 if taken at night, otherwise 0.',
            },
            'meal_relation': {
              'type': 'STRING',
              'enum': ['before_meal', 'after_meal', 'anytime'],
            },
            'duration_days': {
              'type': 'INTEGER',
              'description':
                  'Number of days to take the medicine; 0 for ongoing (চলবে).',
            },
            'confidence': {
              'type': 'STRING',
              'enum': ['high', 'low'],
            },
            'notes': {
              'type': 'STRING',
              'description':
                  'Extra dosage notes (e.g. 2 tsp, 30 min before meal, Ongoing (চলবে), or unclear handwriting).',
            },
          },
          'required': [
            'name',
            'bangla_name',
            'morning',
            'afternoon',
            'night',
            'meal_relation',
            'duration_days',
            'confidence',
            'notes',
          ],
        },
      },
    },
    'required': ['medicines'],
  };

  final http.Client _httpClient;
  final String? _apiKeyOverride;
  final String? _modelOverride;

  String get _apiKey {
    if (_apiKeyOverride != null) return _apiKeyOverride.trim();
    if (!dotenv.isInitialized) return '';
    return (dotenv.env['GEMINI_API_KEY'] ?? '').trim();
  }

  String get _model {
    if (_modelOverride != null && _modelOverride.trim().isNotEmpty) {
      return _modelOverride.trim();
    }
    if (dotenv.isInitialized) {
      final envModel = (dotenv.env['GEMINI_MODEL'] ?? '').trim();
      if (envModel.isNotEmpty) return envModel;
    }
    return defaultModel;
  }

  /// Extracts a list of editable [ExtractedMedicine] items from a cropped image file.
  Future<List<ExtractedMedicine>> extractMedicinesFromImage(
    String imagePath,
  ) async {
    final file = File(imagePath);
    if (!await file.exists()) {
      throw const PrescriptionExtractionException(
        'Cropped prescription image could not be found. Please capture again.',
      );
    }
    final bytes = await file.readAsBytes();
    final mimeType = _mimeTypeForPath(imagePath);
    return extractMedicinesFromBytes(bytes, mimeType: mimeType);
  }

  /// Extracts medicines from raw image [bytes] with the specified [mimeType].
  Future<List<ExtractedMedicine>> extractMedicinesFromBytes(
    List<int> bytes, {
    String mimeType = 'image/jpeg',
  }) async {
    final apiKey = _apiKey;
    if (apiKey.isEmpty || apiKey == 'your_gemini_api_key_here') {
      throw const PrescriptionExtractionException(
        'Missing Gemini API key. Add GEMINI_API_KEY to your .env file and restart the app.',
      );
    }

    final uri = Uri.parse('$_baseUrl/$_model:generateContent');
    final requestPayload = <String, Object>{
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'text':
                  'Read this cropped prescription image and extract all medicines into the required JSON schema.',
            },
            {
              'inlineData': {
                'mimeType': mimeType,
                'data': base64Encode(bytes),
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': _responseSchema,
      },
    };

    http.Response response;
    try {
      response = await _httpClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode(requestPayload),
          )
          .timeout(_requestTimeout);
    } on SocketException {
      throw const PrescriptionExtractionException(
        'No internet connection. Prescription scanning needs internet, while saved reminders work completely offline.',
      );
    } on TimeoutException {
      throw const PrescriptionExtractionException(
        'The request timed out. Please check your connection and try again.',
      );
    } on http.ClientException catch (error) {
      throw PrescriptionExtractionException(
        'Network error while contacting Gemini: ${error.message}',
      );
    }

    if (response.statusCode != 200) {
      throw PrescriptionExtractionException(
        _formatApiError(response.statusCode, response.body),
      );
    }

    return parseGenerateContentResponse(response.body);
  }

  /// Parses the full Gemini `generateContent` HTTP JSON response body into
  /// a list of [ExtractedMedicine] drafts.
  static List<ExtractedMedicine> parseGenerateContentResponse(
    String responseBody,
  ) {
    final Object? decoded = _safeJsonDecode(responseBody);
    if (decoded is! Map<String, dynamic>) {
      throw const PrescriptionExtractionException(
        'Unexpected response format from Gemini API.',
      );
    }

    final candidates = decoded['candidates'];
    if (candidates is! List<dynamic> || candidates.isEmpty) {
      throw const PrescriptionExtractionException(
        'Could not read the prescription image. Try taking a brighter, closer photo.',
      );
    }

    final firstCandidate = candidates.first;
    if (firstCandidate is! Map<String, dynamic>) {
      throw const PrescriptionExtractionException(
        'Invalid candidate payload returned by Gemini API.',
      );
    }

    final content = firstCandidate['content'];
    if (content is! Map<String, dynamic>) {
      throw const PrescriptionExtractionException(
        'No extracted content returned. Please retake the photo clearly.',
      );
    }

    final parts = content['parts'];
    if (parts is! List<dynamic> || parts.isEmpty) {
      throw const PrescriptionExtractionException(
        'Gemini returned an empty response. Please try again.',
      );
    }

    final textBuffer = StringBuffer();
    for (final part in parts) {
      if (part is Map<String, dynamic>) {
        final text = part['text'];
        if (text is String) {
          textBuffer.write(text);
        }
      }
    }

    return parseExtractedMedicinesJson(textBuffer.toString());
  }

  /// Parses the model's raw JSON text matching `{"medicines": [...]}`.
  static List<ExtractedMedicine> parseExtractedMedicinesJson(String rawText) {
    final cleaned = _stripCodeFences(rawText).trim();
    if (cleaned.isEmpty) {
      throw const PrescriptionExtractionException(
        'No medicines could be read from the image. Try cropping tighter around the medicine list.',
      );
    }

    final Object? parsed = _safeJsonDecode(cleaned);
    if (parsed is! Map<String, dynamic>) {
      throw const PrescriptionExtractionException(
        'The AI response was not valid JSON. Please try scanning again.',
      );
    }

    final medicinesRaw = parsed['medicines'];
    if (medicinesRaw is! List<dynamic>) {
      throw const PrescriptionExtractionException(
        'Missing "medicines" list in extracted response.',
      );
    }

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final medicines = <ExtractedMedicine>[];
    for (var i = 0; i < medicinesRaw.length; i++) {
      final item = medicinesRaw[i];
      if (item is Map<String, dynamic>) {
        medicines.add(
          ExtractedMedicine.fromJson(item, localId: 'med_${timestamp}_$i'),
        );
      }
    }

    if (medicines.isEmpty) {
      throw const PrescriptionExtractionException(
        'No medicines were detected in the cropped image. Please retake or adjust the crop around the Rx list.',
      );
    }

    return medicines;
  }

  static String _mimeTypeForPath(String filePath) {
    return switch (p.extension(filePath).toLowerCase()) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.heic' || '.heif' => 'image/heic',
      _ => 'image/jpeg',
    };
  }

  static Object? _safeJsonDecode(String source) {
    try {
      return jsonDecode(source);
    } on FormatException {
      return null;
    }
  }

  static String _stripCodeFences(String text) {
    var trimmed = text.trim();
    if (trimmed.startsWith('```')) {
      final firstNewline = trimmed.indexOf('\n');
      if (firstNewline != -1) {
        trimmed = trimmed.substring(firstNewline + 1);
      }
      if (trimmed.endsWith('```')) {
        trimmed = trimmed.substring(0, trimmed.length - 3);
      }
    }
    return trimmed;
  }

  static String _formatApiError(int statusCode, String body) {
    final decoded = _safeJsonDecode(body);
    String? apiMessage;
    if (decoded is Map<String, dynamic>) {
      final error = decoded['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        apiMessage = error['message'] as String;
      }
    }

    return switch (statusCode) {
      400 =>
        'Gemini rejected the image request${apiMessage != null ? ': $apiMessage' : '.'}',
      401 || 403 =>
        'Invalid Gemini API key. Check GEMINI_API_KEY in your .env file.',
      429 =>
        'Gemini API rate limit reached. Wait a moment and try scanning again.',
      >= 500 =>
        'Gemini service is temporarily unavailable ($statusCode). Please try again shortly.',
      _ =>
        'Gemini request failed (HTTP $statusCode)${apiMessage != null ? ': $apiMessage' : '.'}',
    };
  }
}
