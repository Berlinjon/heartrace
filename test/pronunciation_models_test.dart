import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/pronunciation/pronunciation_models.dart';
import 'package:heartrace/core/recording/voice_recorder_service.dart';

void main() {
  group('PronunciationErrorType', () {
    test('parses raw Azure error types case-insensitively', () {
      expect(
        PronunciationErrorType.fromRaw('Mispronunciation'),
        PronunciationErrorType.mispronunciation,
      );
      expect(
        PronunciationErrorType.fromRaw('omission'),
        PronunciationErrorType.omission,
      );
      expect(
        PronunciationErrorType.fromRaw('Insertion'),
        PronunciationErrorType.insertion,
      );
      expect(
        PronunciationErrorType.fromRaw('UnexpectedBreak'),
        PronunciationErrorType.unexpectedBreak,
      );
      expect(PronunciationErrorType.fromRaw('None'), PronunciationErrorType.none);
      expect(PronunciationErrorType.fromRaw(null), PronunciationErrorType.none);
    });

    test('identifies issue types', () {
      expect(PronunciationErrorType.mispronunciation.hasIssue, isTrue);
      expect(PronunciationErrorType.omission.hasIssue, isTrue);
      expect(PronunciationErrorType.insertion.hasIssue, isTrue);
      expect(PronunciationErrorType.none.hasIssue, isFalse);
    });
  });

  group('PronunciationResult', () {
    test('supports JSON round-trip and score thresholds', () {
      final now = DateTime.utc(2026, 12, 30, 12, 0);
      final original = PronunciationResult(
        overallScore: 68.5,
        accuracyScore: 72.0,
        fluencyScore: 65.0,
        completenessScore: 80.0,
        recognizedText: 'hello world',
        provider: 'azure_speech',
        assessedAt: now,
        words: const [
          WordPronunciationScore(
            word: 'hello',
            accuracyScore: 90,
            phonemes: [PhonemeScore(phoneme: 'hh', accuracyScore: 92)],
          ),
          WordPronunciationScore(
            word: 'world',
            accuracyScore: 54,
            errorType: PronunciationErrorType.mispronunciation,
          ),
        ],
      );

      expect(original.needsReview, isTrue);
      expect(original.isMastered, isFalse);

      final restored = PronunciationResult.fromJson(original.toJson());
      expect(restored.overallScore, 68.5);
      expect(restored.provider, 'azure_speech');
      expect(restored.assessedAt, now);
      expect(restored.words.length, 2);
      expect(restored.words[0].phonemes.first.phoneme, 'hh');
      expect(
        restored.words[1].errorType,
        PronunciationErrorType.mispronunciation,
      );

      const mastered = PronunciationResult(
        overallScore: 88,
        accuracyScore: 90,
        fluencyScore: 85,
        completenessScore: 100,
      );
      expect(mastered.needsReview, isFalse);
      expect(mastered.isMastered, isTrue);
    });
  });

  group('VoiceRecordingClip', () {
    test('flags recordings shorter than minimum duration', () {
      const shortClip = VoiceRecordingClip(
        filePath: '/tmp/a.wav',
        duration: Duration(milliseconds: 599),
      );
      const validClip = VoiceRecordingClip(
        filePath: '/tmp/b.wav',
        duration: Duration(milliseconds: 600),
      );
      expect(shortClip.isTooShort, isTrue);
      expect(validClip.isTooShort, isFalse);
    });
  });
}
