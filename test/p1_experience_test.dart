import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/stats/study_stats.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/library/library_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:heartrace/features/stats/study_stats_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_engine.dart';

void main() {
  group('StudyStats model and storage', () {
    test('tracks same-day duration, consecutive streak, and stale reset', () {
      final day1 = DateTime(2026, 12, 20, 10, 0);
      final day2 = DateTime(2026, 12, 21, 9, 0);
      final day4 = DateTime(2026, 12, 23, 9, 0);

      var stats = const StudyStats();
      stats = stats.addListeningSeconds(90, now: day1);
      expect(stats.todaySeconds, 90);
      expect(stats.totalSeconds, 90);
      expect(stats.streakDays, 1);

      stats = stats.addListeningSeconds(150, now: day1);
      expect(stats.todaySeconds, 240);
      expect(stats.streakDays, 1);

      // Next day: todaySeconds resets to new session, streak increments to 2.
      expect(stats.effectiveTodaySeconds(now: day2), 0);
      expect(stats.effectiveStreakDays(now: day2), 1);
      stats = stats.addListeningSeconds(60, now: day2);
      expect(stats.todaySeconds, 60);
      expect(stats.totalSeconds, 300);
      expect(stats.streakDays, 2);

      // Skipping a day breaks streak.
      expect(stats.effectiveStreakDays(now: day4), 0);
      stats = stats.addListeningSeconds(30, now: day4);
      expect(stats.streakDays, 1);
      expect(stats.totalSeconds, 330);
    });

    test('formatStudyDuration formats seconds cleanly', () {
      expect(formatStudyDuration(0), '0 分钟');
      expect(formatStudyDuration(45), '<1 分钟');
      expect(formatStudyDuration(720), '12 分钟');
      expect(formatStudyDuration(3600), '1 小时');
      expect(formatStudyDuration(4500), '1 小时 15 分');
    });

    test('SharedPreferencesStudyStatsStorage persists and reloads', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesStudyStatsStorage(prefs);

      const saved = StudyStats(
        todaySeconds: 420,
        totalSeconds: 1800,
        streakDays: 5,
        lastStudyDate: '2026-12-29',
      );
      await storage.save(saved);

      final loaded = storage.loadSync();
      expect(loaded.todaySeconds, 420);
      expect(loaded.totalSeconds, 1800);
      expect(loaded.streakDays, 5);
      expect(loaded.lastStudyDate, '2026-12-29');
    });
  });

  group('P1 PlayerPage tap-word card & progress markers', () {
    const track = PlaybackTrack(
      mediaId: 10,
      title: 'P1 Track',
      filePath: '/tmp/p1.mp3',
      cueCount: 2,
    );
    const cues = [
      TimedSubtitle(
        idx: 0,
        startMs: 1000,
        endMs: 4000,
        en: 'Practice listening daily.',
        zh: '每天练习听力。',
      ),
      TimedSubtitle(
        idx: 1,
        startMs: 5000,
        endMs: 8000,
        en: 'Focus on every phrase.',
        zh: '专注每一个短语。',
      ),
    ];

    testWidgets(
      'tapping word in active cue opens pre-selected word card and progress shows favorite markers',
      (tester) async {
        final engine = FakeAudioEngine(
          trackDuration: const Duration(seconds: 20),
        );
        final storage = InMemoryPlaybackStorage();
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await db.close();
          await engine.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              audioEngineProvider.overrideWithValue(engine),
              playbackStorageProvider.overrideWithValue(storage),
              appSettingsStorageProvider.overrideWithValue(
                InMemoryAppSettingsStorage(),
              ),
              mediaSubtitlesProvider(track.mediaId).overrideWith(
                (_) async => cues,
              ),
              favoritedSentenceStartMsProvider(track.mediaId).overrideWith(
                (_) => Stream.value(const {1000, 5000}),
              ),
            ],
            child: const MaterialApp(
              home: PlayerPage(initialTrack: track),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Progress bar renders marker dots for both favorited sentences.
        expect(find.byKey(const ValueKey('fav_marker_1000')), findsOneWidget);
        expect(find.byKey(const ValueKey('fav_marker_5000')), findsOneWidget);

        // Move playback into cue 0 so cue 0 is active with tappable word spans.
        engine.emitPosition(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();

        final textWidget = tester.widget<Text>(
          find.text('Practice listening daily.'),
        );
        final root = textWidget.textSpan as TextSpan;
        final listeningSpan = root.children!
            .whereType<TextSpan>()
            .firstWhere((s) => s.text == 'listening');
        expect(listeningSpan.recognizer, isA<TapGestureRecognizer>());
        (listeningSpan.recognizer! as TapGestureRecognizer).onTap?.call();
        await tester.pumpAndSettle();

        // Word collect sheet opens with 'listening' pre-selected and Save enabled.
        expect(find.text('收藏生词'), findsOneWidget);
        final saveBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '收藏生词'),
        );
        expect(saveBtn.onPressed, isNotNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
      },
    );
  });

  group('P1 LibraryPage study stats card', () {
    testWidgets('shows today duration, streak, and favorites count',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final docsDir = Directory.systemTemp.createTempSync('heartrace_p1_lib_');
      addTearDown(() async {
        await db.close();
        if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
      });

      await tester.runAsync(() async {
        await db.insertMediaWithLines(
          title: 'Test Audio',
          audioRelPath: 'media/test/audio.mp3',
          lines: (_) => const [],
        );
      });

      final today = formatStudyDate(DateTime.now());
      final statsStorage = InMemoryStudyStatsStorage(
        StudyStats(
          todaySeconds: 900,
          totalSeconds: 3600,
          streakDays: 4,
          lastStudyDate: today,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            docsDirProvider.overrideWith((_) async => docsDir),
            studyStatsStorageProvider.overrideWithValue(statsStorage),
            favoritesListProvider.overrideWith(
              (_) => Stream.value(const <Favorite>[]),
            ),
          ],
          child: const MaterialApp(home: LibraryPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('study_stats_card')), findsOneWidget);
      expect(find.text('15 分钟'), findsOneWidget);
      expect(find.text('4 天'), findsOneWidget);
      expect(find.text('0 条'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  });
}
