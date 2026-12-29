import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/player/subtitle_sync_view.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('active English cue moves word highlight as playback advances', (
    tester,
  ) async {
    final posController = StreamController<Duration>.broadcast();
    addTearDown(posController.close);

    const cues = [
      TimedSubtitle(
        idx: 0,
        startMs: 1000,
        endMs: 5000,
        en: 'I love practicing English.',
        zh: '我喜欢练习英语。',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playbackPositionStreamProvider.overrideWith(
            (_) => posController.stream,
          ),
          appSettingsStorageProvider.overrideWithValue(
            InMemoryAppSettingsStorage(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SubtitleSyncView(
              cues: cues,
              mode: SubtitleDisplayMode.bilingual,
              onCueTap: (_) {},
            ),
          ),
        ),
      ),
    );

    // At 1050ms -> first word ("I") should have active highlight background.
    posController.add(const Duration(milliseconds: 1050));
    await tester.pump();

    List<TextSpan> getWordSpans() {
      final textWidget = tester.widget<Text>(
        find.text('I love practicing English.'),
      );
      final root = textWidget.textSpan as TextSpan;
      return root.children!
          .whereType<TextSpan>()
          .where((s) => (s.text ?? '').trim().isNotEmpty)
          .toList();
    }

    final earlySpans = getWordSpans();
    expect(earlySpans.first.style?.backgroundColor, isNotNull);
    expect(earlySpans.last.style?.backgroundColor, isNull);

    // At 4600ms -> last word ("English.") should have active highlight background.
    posController.add(const Duration(milliseconds: 4600));
    await tester.pump();

    final lateSpans = getWordSpans();
    expect(lateSpans.first.style?.backgroundColor, isNull);
    expect(lateSpans.last.style?.backgroundColor, isNotNull);
  });
}
