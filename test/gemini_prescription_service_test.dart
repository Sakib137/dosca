import 'dart:convert';

import 'package:dosca/core/services/gemini_prescription_service.dart';
import 'package:dosca/data/models/extracted_medicine.dart';
import 'package:dosca/data/models/meal_relation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'sends strict JSON schema payload to gemini-3.8-flash and parses Bangla/English prescriptions',
    () async {
      Uri? capturedUri;
      Map<String, String>? capturedHeaders;
      Map<String, dynamic>? capturedBody;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;

        final modelJson = jsonEncode({
          'medicines': [
            {
              'name': 'Sergel 20mg',
              'bangla_name': 'সার্জেল ২০ মিলিগ্রাম',
              'morning': 1,
              'afternoon': 0,
              'night': 1,
              'meal_relation': 'before_meal',
              'duration_days': 14,
              'confidence': 'high',
              'notes': 'খাবার ৩০ মিনিট আগে',
            },
            {
              'name': 'Bizoran 5/20',
              'bangla_name': 'বিজোরান ৫/২০',
              'morning': 1,
              'afternoon': 0,
              'night': 0,
              'meal_relation': 'anytime',
              'duration_days': 0,
              'confidence': 'low',
              'notes': 'Ongoing (চলবে) — handwritten strength unclear',
            },
          ],
        });

        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': modelJson},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = GeminiPrescriptionService(
        httpClient: mockClient,
        apiKeyOverride: 'test-api-key-123',
      );

      final extracted = await service.extractMedicinesFromBytes(
        const [1, 2, 3, 4],
        mimeType: 'image/jpeg',
      );

      expect(
        capturedUri.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent',
      );
      expect(capturedHeaders?['x-goog-api-key'], 'test-api-key-123');

      final generationConfig =
          capturedBody?['generationConfig'] as Map<String, dynamic>;
      expect(generationConfig['responseMimeType'], 'application/json');
      expect(generationConfig['responseSchema'], isA<Map<String, dynamic>>());

      expect(extracted.length, 2);
      expect(extracted[0].name, 'Sergel 20mg');
      expect(extracted[0].banglaName, 'সার্জেল ২০ মিলিগ্রাম');
      expect(extracted[0].dosagePattern, '1+0+1');
      expect(extracted[0].mealRelation, MealRelation.beforeMeal);
      expect(extracted[0].durationDays, 14);
      expect(extracted[0].confidence, ExtractionConfidence.high);

      expect(extracted[1].name, 'Bizoran 5/20');
      expect(extracted[1].isOngoing, isTrue);
      expect(extracted[1].isLowConfidence, isTrue);
    },
  );

  test('throws clear error when GEMINI_API_KEY is missing or placeholder', () {
    final service = GeminiPrescriptionService(
      httpClient: MockClient((_) async => http.Response('', 200)),
      apiKeyOverride: 'your_gemini_api_key_here',
    );

    expect(
      () => service.extractMedicinesFromBytes(const [1, 2, 3]),
      throwsA(
        isA<PrescriptionExtractionException>().having(
          (e) => e.message,
          'message',
          contains('Missing Gemini API key'),
        ),
      ),
    );
  });

  test('surfaces user-friendly error on HTTP 429 rate limit', () {
    final service = GeminiPrescriptionService(
      httpClient: MockClient((_) async => http.Response('{}', 429)),
      apiKeyOverride: 'valid-key',
    );

    expect(
      () => service.extractMedicinesFromBytes(const [1, 2, 3]),
      throwsA(
        isA<PrescriptionExtractionException>().having(
          (e) => e.message,
          'message',
          contains('rate limit'),
        ),
      ),
    );
  });
}
