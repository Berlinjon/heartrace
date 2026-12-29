import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/subtitle/subtitle.dart';

void main() {
  const ids = [
    'a1_coffee_shop',
    'a2_weekend_trip',
    'b1_remote_work',
    'b2_team_feedback',
    'c1_city_library',
    'c2_digital_attention',
  ];

  test(
    'all 6 built-in A1-C2 mp3 assets exist and stay within 2.5 MB total',
    () {
      var totalBytes = 0;
      for (final id in ids) {
        final file = File('assets/builtin/$id.mp3');
        expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
        final size = file.lengthSync();
        expect(size, greaterThan(10000), reason: '${file.path} too small');
        totalBytes += size;
      }
      expect(totalBytes, lessThanOrEqualTo(2621440));
    },
  );

  test('all 6 built-in A1-C2 srt assets parse to 7 valid bilingual cues', () {
    for (final id in ids) {
      final file = File('assets/builtin/$id.srt');
      expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
      final raw = file.readAsStringSync();
      final cues = splitBilingual(parseSubtitle(raw));
      expect(cues.length, 7, reason: '$id should have 7 cues');
      for (var i = 0; i < cues.length; i++) {
        final cue = cues[i];
        expect(cue.en.trim(), isNotEmpty, reason: '$id cue $i empty en');
        expect(cue.zh.trim(), isNotEmpty, reason: '$id cue $i empty zh');
        expect(
          cue.startMs,
          lessThan(cue.endMs),
          reason: '$id cue $i invalid time range',
        );
        if (i > 0) {
          expect(
            cue.startMs,
            greaterThanOrEqualTo(cues[i - 1].endMs),
            reason: '$id cue $i overlaps previous cue',
          );
        }
      }
    }
  });
}
