import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/dictionary/word_dictionary_service.dart';
import 'package:heartrace/core/review/review_schedule_service.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/features/library/library_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'fake_audio_engine.dart';

void main() {
  group('WordDictionaryService（混合查词）', () {
    test('离线核心词库命中基础词与常见词形变化', () async {
      final service = WordDictionaryService();

      final direct = await service.lookup('Fluency', allowOnline: false);
      expect(direct, isNotNull);
      expect(direct!.source, WordLookupSource.offline);
      expect(direct.phonetic, isNotEmpty);
      expect(direct.definition, contains('流利'));

      final inflected = await service.lookup('habits', allowOnline: false);
      expect(inflected, isNotNull);
      expect(inflected!.word, 'habit');
      expect(inflected.definition, contains('习惯'));
    });

    test('未开启在线查词时不发网络请求；开启后可解析 Free Dictionary JSON', () async {
      var called = 0;
      final service = WordDictionaryService(
        httpGet: (uri) async {
          called++;
          return (
            statusCode: 200,
            body: jsonEncode([
              {
                'word': 'serendipity',
                'phonetic': '/ˌsɛrənˈdɪpɪti/',
                'meanings': [
                  {
                    'partOfSpeech': 'noun',
                    'definitions': [
                      {
                        'definition': 'An unsought, unintended good fortune.',
                        'example': 'Finding the book was pure serendipity.',
                      },
                    ],
                  },
                ],
              },
            ]),
          );
        },
      );

      final offRes = await service.lookup('serendipity', allowOnline: false);
      expect(offRes, isNull);
      expect(called, 0);

      final onRes = await service.lookup('serendipity', allowOnline: true);
      expect(onRes, isNotNull);
      expect(called, 1);
      expect(onRes!.source, WordLookupSource.online);
      expect(onRes.phonetic, '/ˌsɛrənˈdɪpɪti/');
      expect(onRes.partOfSpeech, 'noun');
      expect(onRes.definition, contains('good fortune'));
      expect(onRes.example, contains('pure serendipity'));
    });
  });

  group('ReviewScheduleService（间隔复习调度）', () {
    late AppDatabase db;
    late ReviewScheduleService service;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      service = ReviewScheduleService(db);
    });

    tearDown(() => db.close());

    test('评分低分重置为 1 天，高分与手动已复习按 1→3→7→14 天推进', () async {
      final mediaId = await db.insertMediaWithLines(
        title: 'Review Episode',
        audioRelPath: 'media/1/audio.mp3',
        lines: (_) => const [],
      );
      final day0 = DateTime(2026, 12, 30, 9, 0);

      // 首次高分 -> stage 0 (1天后)
      await service.recordPronunciationResult(
        mediaId: mediaId,
        score: 85,
        now: day0,
      );
      var row = await db.findReviewSchedule(mediaId);
      expect(row!.stage, 0);
      expect(row.nextReviewAt, day0.add(const Duration(days: 1)));

      // 标记已复习 -> stage 1 (3天后)
      final nextDays = await service.markReviewed(mediaId: mediaId, now: day0);
      expect(nextDays, 3);
      row = await db.findReviewSchedule(mediaId);
      expect(row!.stage, 1);
      expect(row.nextReviewAt, day0.add(const Duration(days: 3)));

      // 评分低于 70 -> 重置回 stage 0 (1天后)
      await service.recordPronunciationResult(
        mediaId: mediaId,
        score: 58,
        now: day0,
      );
      row = await db.findReviewSchedule(mediaId);
      expect(row!.stage, 0);
      expect(row.lastScore, 58);
      expect(row.nextReviewAt, day0.add(const Duration(days: 1)));
    });
  });

  group('v1.3 UI 闭环测试', () {
    late AppDatabase db;
    late Directory tmpDir;
    late FakeAudioEngine engine;
    late InMemoryPlaybackStorage storage;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      tmpDir = Directory.systemTemp.createTempSync('heartrace_v1_3_ui');
      engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
      storage = InMemoryPlaybackStorage();
    });

    tearDown(() async {
      await engine.dispose();
      await db.close();
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    });

    testWidgets('资料库展示「今日待复习」卡片、标题搜索与播放进度条', (tester) async {
      final id1 = (await tester.runAsync(() async {
        final id = await db.insertMediaWithLines(
          title: 'TED Shadowing Practice',
          audioRelPath: 'media/1/a.mp3',
          lines: (_) => const [],
        );
        await db.insertMediaWithLines(
          title: 'BBC News Daily',
          audioRelPath: 'media/2/b.mp3',
          lines: (_) => const [],
        );
        await db.upsertReviewSchedule(
          mediaId: id,
          stage: 0,
          nextReviewAt: DateTime.now().subtract(const Duration(hours: 2)),
          lastScore: 66,
        );
        await storage.savePosition(id, const Duration(seconds: 30));
        await storage.saveDuration(id, const Duration(seconds: 60));
        return id;
      }))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            docsDirProvider.overrideWith((ref) async => tmpDir),
            audioEngineProvider.overrideWithValue(engine),
            playbackStorageProvider.overrideWithValue(storage),
          ],
          child: const MaterialApp(home: LibraryPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 展示「今日待复习」卡片与播放进度条
      expect(find.byKey(const ValueKey('due_review_card')), findsOneWidget);
      expect(find.text('今日待复习（1）'), findsOneWidget);
      expect(find.byKey(ValueKey('library_progress_$id1')), findsOneWidget);

      // 2. 点击「已复习」推进排期后卡片消失
      await tester.tap(find.byKey(ValueKey('mark_reviewed_$id1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('due_review_card')), findsNothing);

      // 3. 搜索过滤标题
      await tester.enterText(
        find.byKey(const ValueKey('library_search_field')),
        'BBC',
      );
      await tester.pumpAndSettle();
      expect(find.text('BBC News Daily'), findsOneWidget);
      expect(find.text('TED Shadowing Practice'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });

    testWidgets('播放页支持「仅播难句模式」与点词即查离线释义卡', (tester) async {
      final seeded = (await tester.runAsync(() async {
        final audioDir = Directory(p.join(tmpDir.path, 'media', '1'))
          ..createSync(recursive: true);
        final file = File(p.join(audioDir.path, 'audio.mp3'))
          ..writeAsStringSync('fake-mp3');
        final id = await db.insertMediaWithLines(
          title: 'Daily Fluency',
          audioRelPath: 'media/1/audio.mp3',
          lines: (mediaId) => [
            SubtitleLinesCompanion.insert(
              mediaId: mediaId,
              idx: 0,
              startMs: 1000,
              endMs: 4000,
              en: const Value('Consistent habits build fluency.'),
              zh: const Value('持续习惯造就流利表达。'),
            ),
            SubtitleLinesCompanion.insert(
              mediaId: mediaId,
              idx: 1,
              startMs: 10000,
              endMs: 14000,
              en: const Value('Focus sharpens intuition.'),
              zh: const Value('专注提升语感。'),
            ),
          ],
        );
        await db.toggleSentenceFavorite(
          mediaId: id,
          mediaTitle: 'Daily Fluency',
          startMs: 10000,
          endMs: 14000,
          en: 'Focus sharpens intuition.',
          zh: '专注提升语感。',
        );
        return (
          mediaId: id,
          track: PlaybackTrack(
            mediaId: id,
            title: 'Daily Fluency',
            filePath: file.path,
            cueCount: 2,
          ),
        );
      }))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            docsDirProvider.overrideWith((ref) async => tmpDir),
            audioEngineProvider.overrideWithValue(engine),
            playbackStorageProvider.overrideWithValue(storage),
            appSettingsStorageProvider.overrideWithValue(
              InMemoryAppSettingsStorage(),
            ),
          ],
          child: MaterialApp(home: PlayerPage(initialTrack: seeded.track)),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 开启「仅播难句模式」，播放器自动跳到收藏难句（10000ms）
      final favOnlyBtn = find.byKey(const ValueKey('toggle_favorites_only_btn'));
      expect(favOnlyBtn, findsOneWidget);
      await tester.tap(favOnlyBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('仅播难句模式'), findsOneWidget);
      expect(engine.seekHistory.last, const Duration(milliseconds: 10000));

      // 2. 打开收词弹窗并点击「fluency」，离线词库立即展示音标与中文释义，并可一键填入备注
      await tester.tap(find.byKey(const ValueKey('fav_word_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('fluency'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('word_lookup_card')), findsOneWidget);
      expect(find.text('离线词库'), findsOneWidget);
      expect(find.textContaining('流利'), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey('word_lookup_fill_note_btn')),
      );
      await tester.pumpAndSettle();
      final noteField = tester.widget<TextField>(find.byType(TextField));
      expect(noteField.controller!.text, contains('流利'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  });
}
