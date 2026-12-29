import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';

void main() {
  const cues = [
    TimedSubtitle(
      idx: 0,
      startMs: 1000,
      endMs: 3000,
      en: 'Hello everyone.',
      zh: '大家好。',
    ),
    TimedSubtitle(
      idx: 1,
      startMs: 3500,
      endMs: 6000,
      en: 'Welcome to HearTrace.',
      zh: '欢迎来到听迹。',
    ),
    TimedSubtitle(
      idx: 2,
      startMs: 6000,
      endMs: 9000,
      en: 'Let us practice listening.',
      zh: '让我们练习听力。',
    ),
  ];

  group('findActiveCueIndex', () {
    test('空字幕列表与首句之前返回 -1', () {
      expect(findActiveCueIndex(const [], 1500), -1);
      expect(findActiveCueIndex(cues, 0), -1);
      expect(findActiveCueIndex(cues, 999), -1);
      expect(findActiveCueIndex(cues, -500), -1);
    });

    test('通过二分查找精准定位当前句，且句间短暂停顿不闪烁', () {
      expect(findActiveCueIndex(cues, 1000), 0);
      expect(findActiveCueIndex(cues, 2999), 0);
      // 句间间隙（3000..3499）保持上一句高亮，避免频繁闪烁
      expect(findActiveCueIndex(cues, 3200), 0);
      expect(findActiveCueIndex(cues, 3500), 1);
      // 紧密相邻的边界（6000ms）立刻切到下一句
      expect(findActiveCueIndex(cues, 6000), 2);
      expect(findActiveCueIndex(cues, 8999), 2);
      // 超过最后一句后保留最后一句定位
      expect(findActiveCueIndex(cues, 12000), 2);
    });

    test('大批量字幕（2000 句）仍能准确快速定位', () {
      final large = List.generate(
        2000,
        (i) => TimedSubtitle(
          idx: i,
          startMs: i * 2000,
          endMs: (i + 1) * 2000,
          en: 'Line $i',
        ),
      );
      expect(findActiveCueIndex(large, 0), 0);
      expect(findActiveCueIndex(large, 1999), 0);
      expect(findActiveCueIndex(large, 2000), 1);
      expect(findActiveCueIndex(large, 1234567), 617);
      expect(findActiveCueIndex(large, 3999999), 1999);
    });
  });

  group('SubtitleDisplayMode', () {
    test('支持双语、仅英、仅中与 M4 预留的盲听隐藏模式编解码', () {
      for (final mode in SubtitleDisplayMode.values) {
        expect(SubtitleDisplayMode.fromStorageKey(mode.storageKey), mode);
      }
      expect(
        SubtitleDisplayMode.fromStorageKey('unknown_value'),
        SubtitleDisplayMode.bilingual,
      );
      expect(SubtitleDisplayMode.hidden.isHidden, isTrue);
      expect(SubtitleDisplayMode.bilingual.showsEnglish, isTrue);
      expect(SubtitleDisplayMode.bilingual.showsChinese, isTrue);
      expect(SubtitleDisplayMode.englishOnly.showsEnglish, isTrue);
      expect(SubtitleDisplayMode.englishOnly.showsChinese, isFalse);
      expect(SubtitleDisplayMode.chineseOnly.showsEnglish, isFalse);
      expect(SubtitleDisplayMode.chineseOnly.showsChinese, isTrue);
      expect(SubtitleDisplayMode.hidden.showsEnglish, isFalse);
      expect(SubtitleDisplayMode.hidden.showsChinese, isFalse);
    });
  });

  group('word-level synced cursor', () {
    test('tokenizeSubtitleLine preserves original text and marks words', () {
      final tokens = tokenizeSubtitleLine('Hello, world!');
      expect(tokens.map((t) => t.text).join(), 'Hello, world!');
      expect(tokens.where((t) => t.isWord).map((t) => t.text).toList(), [
        'Hello,',
        'world!',
      ]);
      expect(tokenizeSubtitleLine('   '), isEmpty);
    });

    test('findActiveWordIndex estimates word position proportionally', () {
      const cue = TimedSubtitle(
        idx: 0,
        startMs: 1000,
        endMs: 5000,
        en: 'I love practicing English.',
      );
      expect(findActiveWordIndex(cue, 500), -1);
      expect(findActiveWordIndex(cue, 1000), 0);
      expect(findActiveWordIndex(cue, 2200), 2);
      expect(findActiveWordIndex(cue, 4999), 3);
      expect(findActiveWordIndex(cue, 5000), 3);
      expect(findActiveWordIndex(cue, 6000), 3);
    });

    test('findActiveWordIndex handles empty text and invalid time range', () {
      const empty = TimedSubtitle(idx: 0, startMs: 1000, endMs: 3000, en: '');
      const zeroDur = TimedSubtitle(
        idx: 0,
        startMs: 1000,
        endMs: 1000,
        en: 'Hello world',
      );
      expect(findActiveWordIndex(empty, 1500), -1);
      expect(findActiveWordIndex(zeroDur, 1000), -1);
    });
  });
}
