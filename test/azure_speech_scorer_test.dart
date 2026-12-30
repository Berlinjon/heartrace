import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/pronunciation/azure_speech_scorer.dart';
import 'package:heartrace/core/pronunciation/pronunciation_config.dart';
import 'package:heartrace/core/pronunciation/pronunciation_models.dart';

void main() {
  group('buildAzurePronunciationHeader', () {
    test('encodes comprehensive phoneme-level assessment config as base64', () {
      final encoded = buildAzurePronunciationHeader(
        referenceText: '  Practice makes perfect. ',
      );
      final decoded = jsonDecode(utf8.decode(base64Decode(encoded)))
          as Map<String, dynamic>;

      expect(decoded['ReferenceText'], 'Practice makes perfect.');
      expect(decoded['GradingSystem'], 'HundredMark');
      expect(decoded['Granularity'], 'Phoneme');
      expect(decoded['Dimension'], 'Comprehensive');
      expect(decoded['EnableMiscue'], true);
    });
  });

  group('parseAzurePronunciationResponse', () {
    test('parses nested PronunciationAssessment response with words and phonemes', () {
      final now = DateTime.utc(2026, 12, 30, 6, 0);
      final payload = <String, dynamic>{
        'RecognitionStatus': 'Success',
        'DisplayText': 'Hello world.',
        'NBest': [
          {
            'Display': 'Hello world.',
            'PronunciationAssessment': {
              'AccuracyScore': 86.0,
              'FluencyScore': 82.0,
              'CompletenessScore': 100.0,
              'PronScore': 88.4,
            },
            'Words': [
              {
                'Word': 'Hello',
                'PronunciationAssessment': {
                  'AccuracyScore': 95.0,
                  'ErrorType': 'None',
                },
                'Phonemes': [
                  {
                    'Phoneme': 'hh',
                    'PronunciationAssessment': {'AccuracyScore': 96.0},
                  },
                ],
              },
              {
                'Word': 'world',
                'PronunciationAssessment': {
                  'AccuracyScore': 62.0,
                  'ErrorType': 'Mispronunciation',
                },
              },
            ],
          },
        ],
      };

      final result = parseAzurePronunciationResponse(payload, now: now);
      expect(result.overallScore, 88.4);
      expect(result.accuracyScore, 86.0);
      expect(result.fluencyScore, 82.0);
      expect(result.completenessScore, 100.0);
      expect(result.recognizedText, 'Hello world.');
      expect(result.provider, 'azure_speech');
      expect(result.assessedAt, now);
      expect(result.words.length, 2);
      expect(result.words[0].phonemes.single.phoneme, 'hh');
      expect(
        result.words[1].errorType,
        PronunciationErrorType.mispronunciation,
      );
    });

    test('throws noSpeechDetected on NoMatch', () {
      expect(
        () => parseAzurePronunciationResponse({'RecognitionStatus': 'NoMatch'}),
        throwsA(
          isA<PronunciationException>().having(
            (e) => e.code,
            'code',
            PronunciationErrorCode.noSpeechDetected,
          ),
        ),
      );
    });

    test('throws unsupportedRegion when assessment scores are absent', () {
      expect(
        () => parseAzurePronunciationResponse({
          'RecognitionStatus': 'Success',
          'NBest': [
            {'Display': 'Hello'},
          ],
        }),
        throwsA(
          isA<PronunciationException>().having(
            (e) => e.code,
            'code',
            PronunciationErrorCode.unsupportedRegion,
          ),
        ),
      );
    });
  });

  group('PronunciationConfig', () {
    test('normalizes region and tracks readiness', () async {
      final storage = InMemoryPronunciationConfigStorage();
      const draft = PronunciationConfig(
        enabled: true,
        azureKey: '  secret-key  ',
        azureRegion: ' EastUS ',
      );
      await storage.save(draft);
      final loaded = await storage.load();

      expect(loaded.isReady, isTrue);
      expect(loaded.normalizedKey, 'secret-key');
      expect(loaded.normalizedRegion, 'eastus');

      await storage.clear();
      expect((await storage.load()).isReady, isFalse);
    });
  });
}
