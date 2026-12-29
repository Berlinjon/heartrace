import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_audio_engine.dart';

void main() {
  const track1 = PlaybackTrack(
    mediaId: 1,
    title: 'Sample 1',
    filePath: '/tmp/sample1.mp3',
    cueCount: 2,
  );
  const track2 = PlaybackTrack(
    mediaId: 2,
    title: 'Sample 2',
    filePath: '/tmp/sample2.mp3',
    cueCount: 2,
  );
  const cues = [
    TimedSubtitle(
      idx: 0,
      startMs: 1000,
      endMs: 3000,
      en: 'Good morning everyone.',
      zh: '大家早上好。',
    ),
    TimedSubtitle(
      idx: 1,
      startMs: 3500,
      endMs: 6000,
      en: 'Let us begin the lesson.',
      zh: '我们开始上课吧。',
    ),
  ];

  group('P0 controller logic', () {
    test('subtitle offset persists per media and shifts cue seeking', () async {
      final engine = FakeAudioEngine();
      final storage = InMemoryPlaybackStorage();
      final container = ProviderContainer(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track1);
      expect(container.read(playerControllerProvider).subtitleOffsetMs, 0);

      await ctl.adjustSubtitleOffsetMs(500);
      expect(container.read(playerControllerProvider).subtitleOffsetMs, 500);
      expect(await storage.loadSubtitleOffsetMs(track1.mediaId), 500);

      // Seeking to cue 0 (startMs: 1000) with +500ms offset seeks to 1500ms.
      await ctl.seekToCue(cues[0]);
      expect(engine.seekHistory.last, const Duration(milliseconds: 1500));

      // Switching to track2 restores track2's own offset (0), switching back restores 500.
      await ctl.openTrack(track2);
      expect(container.read(playerControllerProvider).subtitleOffsetMs, 0);
      await ctl.openTrack(track1);
      expect(container.read(playerControllerProvider).subtitleOffsetMs, 500);

      // Deleting media removes persisted offset.
      await ctl.handleMediaDeleted(track1.mediaId);
      expect(await storage.loadSubtitleOffsetMs(track1.mediaId), 0);
    });

    test(
      'inter-sentence shadowing pause pauses at cue end and resumes',
      () async {
        final engine = FakeAudioEngine();
        final storage = InMemoryPlaybackStorage();
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            playbackStorageProvider.overrideWithValue(storage),
          ],
        );
        addTearDown(container.dispose);

        final ctl = container.read(playerControllerProvider.notifier);
        await ctl.openTrack(track1);
        ctl.setActiveCues(cues);
        ctl.setSentencePauseMode(SentencePauseMode.autoPause);

        // Before cue 0 end: stays playing.
        engine.emitPosition(const Duration(milliseconds: 2500));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(playerControllerProvider).playing, isTrue);

        // Reach cue 0 end (3000ms): auto-pauses.
        engine.emitPosition(const Duration(milliseconds: 3050));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(playerControllerProvider).playing, isFalse);
        expect(
          container.read(playerControllerProvider).isSentencePausing,
          isFalse,
        );

        // Test timed pause mode (1.5s) enters isSentencePausing and cancels on manual play.
        ctl.setSentencePauseMode(SentencePauseMode.seconds1_5);
        await ctl.seek(const Duration(milliseconds: 1000));
        await ctl.play();
        engine.emitPosition(const Duration(milliseconds: 3050));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(playerControllerProvider).playing, isFalse);
        expect(
          container.read(playerControllerProvider).isSentencePausing,
          isTrue,
        );

        await ctl.play();
        expect(container.read(playerControllerProvider).playing, isTrue);
        expect(
          container.read(playerControllerProvider).isSentencePausing,
          isFalse,
        );
      },
    );

    test('sleep timer pauses playback when countdown finishes and on endOfTrack', () async {
      final engine = FakeAudioEngine();
      final storage = InMemoryPlaybackStorage();
      final container = ProviderContainer(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track1);
      expect(container.read(playerControllerProvider).playing, isTrue);

      // Fast 1-second custom countdown.
      ctl.setSleepTimer(
        SleepTimerPreset.min15,
        customDuration: const Duration(seconds: 1),
      );
      expect(container.read(playerControllerProvider).hasSleepTimer, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(container.read(playerControllerProvider).playing, isFalse);
      expect(container.read(playerControllerProvider).hasSleepTimer, isFalse);

      // endOfTrack cancels active loop and clears timer upon track completion.
      await ctl.play();
      await ctl.setSingleCueLoop(
        start: const Duration(seconds: 1),
        end: const Duration(seconds: 3),
        seekToStart: false,
      );
      ctl.setSleepTimer(SleepTimerPreset.endOfTrack);
      engine.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerControllerProvider).hasSleepTimer, isFalse);
      expect(container.read(playerControllerProvider).loopRange, isNull);
    });
  });

  group('P0 PlayerPage UI', () {
    testWidgets(
      'Chinese spoiler shield reveals single cue on tap without seeking',
      (tester) async {
        final engine = FakeAudioEngine();
        final storage = InMemoryPlaybackStorage();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              audioEngineProvider.overrideWithValue(engine),
              playbackStorageProvider.overrideWithValue(storage),
              appSettingsStorageProvider.overrideWithValue(
                InMemoryAppSettingsStorage(),
              ),
              mediaSubtitlesProvider(track1.mediaId)
                  .overrideWith((_) async => cues),
              favoritedSentenceStartMsProvider(track1.mediaId)
                  .overrideWith((_) => Stream.value(const <int>{})),
            ],
            child: const MaterialApp(home: PlayerPage(initialTrack: track1)),
          ),
        );
        await tester.pumpAndSettle();

        // Initially both Chinese lines are visible.
        expect(find.text('大家早上好。'), findsOneWidget);
        expect(find.text('我们开始上课吧。'), findsOneWidget);

        // Toggle Chinese spoiler mode on.
        await tester.tap(find.byKey(const ValueKey('toggle_zh_spoiler_btn')));
        await tester.pumpAndSettle();

        expect(find.text('大家早上好。'), findsNothing);
        expect(find.text('我们开始上课吧。'), findsNothing);
        expect(find.byKey(const ValueKey('reveal_zh_0')), findsOneWidget);
        expect(find.byKey(const ValueKey('reveal_zh_1')), findsOneWidget);

        // Reveal only sentence 0; sentence 1 remains hidden and no seek occurs.
        final seeksBefore = engine.seekHistory.length;
        await tester.tap(find.byKey(const ValueKey('reveal_zh_0')));
        await tester.pumpAndSettle();

        expect(find.text('大家早上好。'), findsOneWidget);
        expect(find.text('我们开始上课吧。'), findsNothing);
        expect(engine.seekHistory.length, seeksBefore);

        // Tap revealed Chinese text to hide again.
        await tester.tap(find.byKey(const ValueKey('hide_zh_0')));
        await tester.pumpAndSettle();
        expect(find.text('大家早上好。'), findsNothing);
      },
    );

    testWidgets(
      'Player tools sheet controls sentence pause, sleep timer, and subtitle offset',
      (tester) async {
        final engine = FakeAudioEngine();
        final storage = InMemoryPlaybackStorage();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              audioEngineProvider.overrideWithValue(engine),
              playbackStorageProvider.overrideWithValue(storage),
              appSettingsStorageProvider.overrideWithValue(
                InMemoryAppSettingsStorage(),
              ),
              mediaSubtitlesProvider(track1.mediaId)
                  .overrideWith((_) async => cues),
              favoritedSentenceStartMsProvider(track1.mediaId)
                  .overrideWith((_) => Stream.value(const <int>{})),
            ],
            child: const MaterialApp(home: PlayerPage(initialTrack: track1)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('player_tools_btn')));
        await tester.pumpAndSettle();

        expect(find.text('精听工具'), findsOneWidget);
        expect(find.text('0.0s'), findsOneWidget);

        // Adjust subtitle offset +0.5s.
        await tester.tap(find.byKey(const ValueKey('subtitle_offset_plus')));
        await tester.pumpAndSettle();
        expect(find.text('+0.5s'), findsOneWidget);

        // Enable 3s sentence pause and end-of-track sleep timer.
        await tester.tap(find.byKey(const ValueKey('sentence_pause_seconds3')));
        await tester.tap(find.byKey(const ValueKey('sleep_timer_endOfTrack')));
        await tester.pumpAndSettle();

        // Dismiss sheet and verify active tools strip shows all 3 tags.
        Navigator.of(tester.element(find.text('精听工具'))).pop();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('active_tools_status_strip')),
          findsOneWidget,
        );
        expect(find.text('跟读：停顿 3s'), findsOneWidget);
        expect(find.text('定时：播完本篇'), findsOneWidget);
        expect(find.text('字幕 +0.5s'), findsOneWidget);
      },
    );
  });
}
