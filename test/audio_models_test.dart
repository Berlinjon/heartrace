import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';

void main() {
  group('clampPlaybackSpeed', () {
    test('将倍速限制在 0.5 到 2.0 之间并保留两位小数', () {
      expect(clampPlaybackSpeed(0.1), 0.5);
      expect(clampPlaybackSpeed(0.5), 0.5);
      expect(clampPlaybackSpeed(1.25), 1.25);
      expect(clampPlaybackSpeed(1.254), 1.25);
      expect(clampPlaybackSpeed(2.0), 2.0);
      expect(clampPlaybackSpeed(3.5), 2.0);
      expect(clampPlaybackSpeed(double.nan), 1.0);
    });
  });

  group('formatDuration', () {
    test('格式化分秒与小时', () {
      expect(formatDuration(Duration.zero), '00:00');
      expect(formatDuration(const Duration(seconds: -5)), '00:00');
      expect(formatDuration(const Duration(seconds: 9)), '00:09');
      expect(formatDuration(const Duration(minutes: 1, seconds: 5)), '01:05');
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('LoopRange', () {
    test('创建单句循环与 AB 复读区间并校验边界', () {
      final single = LoopRange.singleCue(
        start: const Duration(seconds: 10),
        end: const Duration(seconds: 14),
        maxRepeats: 3,
      );
      expect(single.mode, LoopMode.singleCue);
      expect(single.maxRepeats, 3);
      expect(single.contains(const Duration(seconds: 10)), isTrue);
      expect(single.contains(const Duration(seconds: 12)), isTrue);
      expect(single.contains(const Duration(seconds: 14)), isFalse);
      expect(single.hasReachedEnd(const Duration(seconds: 14)), isTrue);
      expect(single.hasReachedEnd(const Duration(seconds: 15)), isTrue);
      expect(single.hasReachedEnd(const Duration(seconds: 13)), isFalse);

      final ab = LoopRange.abRepeat(
        start: const Duration(seconds: 20),
        end: const Duration(seconds: 35),
      );
      expect(ab.mode, LoopMode.abRepeat);
      expect(ab.maxRepeats, isNull);
    });

    test('非法区间或重复次数抛出 ArgumentError', () {
      expect(
        () => LoopRange.abRepeat(
          start: const Duration(seconds: 10),
          end: const Duration(seconds: 10),
        ),
        throwsArgumentError,
      );
      expect(
        () => LoopRange.abRepeat(
          start: const Duration(seconds: 12),
          end: const Duration(seconds: 8),
        ),
        throwsArgumentError,
      );
      expect(
        () => LoopRange.singleCue(
          start: const Duration(seconds: -1),
          end: const Duration(seconds: 5),
        ),
        throwsArgumentError,
      );
      expect(
        () => LoopRange.singleCue(
          start: const Duration(seconds: 1),
          end: const Duration(seconds: 5),
          maxRepeats: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
