import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/library/import_page.dart';
import 'package:heartrace/features/library/incoming_media_service.dart';
import 'package:heartrace/features/library/library_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_audio_engine.dart';

void main() {
  group('P2 cloze & dictation helpers', () {
    test('selectClozeWordIndices picks content words deterministically', () {
      final tokens = tokenizeSubtitleLine(
        'Practice listening to authentic English conversations.',
      );
      final indices = selectClozeWordIndices(tokens);
      expect(indices.length, 2);
      // Longest content words: conversations (idx 5), listening (idx 1) or authentic (idx 3)
      expect(indices.contains(5), isTrue);

      // Short 2-word sentence is skipped.
      expect(
        selectClozeWordIndices(tokenizeSubtitleLine('Good morning.')),
        isEmpty,
      );
    });

    test('maskClozeWord preserves surrounding punctuation', () {
      expect(maskClozeWord('listening.'), '_____.');
      expect(maskClozeWord('"coffee,"'), '"_____,"');
      expect(maskClozeWord('hello'), '_____');
    });

    test('matchesDictationAnswer ignores case and punctuation', () {
      expect(matchesDictationAnswer('  Listening ', 'listening.'), isTrue);
      expect(matchesDictationAnswer('wrong', 'listening.'), isFalse);
      expect(matchesDictationAnswer('', 'listening.'), isFalse);
    });
  });

  group('P2 library filter & incoming file classification', () {
    test('filterLibraryItems separates builtin, imported, and recent', () {
      final items = [
        MediaItem(
          id: 1,
          title: 'A1 Builtin',
          audioRelPath: 'media/builtin_a1_100/audio.mp3',
          cueCount: 7,
          createdAt: DateTime(2026, 12, 1),
        ),
        MediaItem(
          id: 2,
          title: 'Sample',
          audioRelPath: 'media/sample_200/audio.mp3',
          cueCount: 8,
          createdAt: DateTime(2026, 12, 2),
        ),
        MediaItem(
          id: 3,
          title: 'My Podcast',
          audioRelPath: 'media/300/audio.mp3',
          cueCount: 10,
          createdAt: DateTime(2026, 12, 3),
        ),
      ];
      final recentMap = {1: 1000, 3: 5000};

      expect(filterLibraryItems(items, LibraryFilter.all, recentMap).length, 3);
      expect(
        filterLibraryItems(
          items,
          LibraryFilter.builtin,
          recentMap,
        ).map((e) => e.id).toList(),
        [1, 2],
      );
      expect(
        filterLibraryItems(
          items,
          LibraryFilter.imported,
          recentMap,
        ).map((e) => e.id).toList(),
        [3],
      );
      expect(
        filterLibraryItems(
          items,
          LibraryFilter.recent,
          recentMap,
        ).map((e) => e.id).toList(),
        [3, 1],
      );
    });

    test(
      'classifyIncomingFiles picks audio and subtitle and ignores others',
      () {
        final payload = classifyIncomingFiles([
          '/tmp/readme.pdf',
          '/tmp/episode_01.m4a',
          '/tmp/episode_01.srt',
          '/tmp/extra.mp3',
        ]);
        expect(payload.isEmpty, isFalse);
        expect(payload.audio?.path, '/tmp/episode_01.m4a');
        expect(payload.subtitle?.path, '/tmp/episode_01.srt');

        expect(classifyIncomingFiles(['/tmp/photo.jpg']).isEmpty, isTrue);
      },
    );
  });

  group('P2 widget flows', () {
    testWidgets(
      'PlayerPage cloze mode masks keywords, reveals on tap, and checks dictation spelling',
      (tester) async {
        const track = PlaybackTrack(
          mediaId: 20,
          title: 'Cloze Track',
          filePath: '/tmp/cloze.mp3',
          cueCount: 1,
        );
        const cues = [
          TimedSubtitle(
            idx: 0,
            startMs: 1000,
            endMs: 5000,
            en: 'Careful listening builds confidence.',
            zh: '认真倾听能建立信心。',
          ),
        ];

        final engine = FakeAudioEngine(
          trackDuration: const Duration(seconds: 20),
        );
        final storage = InMemoryPlaybackStorage();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              audioEngineProvider.overrideWithValue(engine),
              playbackStorageProvider.overrideWithValue(storage),
              appSettingsStorageProvider.overrideWithValue(
                InMemoryAppSettingsStorage(),
              ),
              mediaSubtitlesProvider(track.mediaId)
                  .overrideWith((_) async => cues),
              favoritedSentenceStartMsProvider(track.mediaId)
                  .overrideWith((_) => Stream.value(const <int>{})),
            ],
            child: const MaterialApp(home: PlayerPage(initialTrack: track)),
          ),
        );
        await tester.pumpAndSettle();

        engine.emitPosition(const Duration(milliseconds: 1500));
        await tester.pumpAndSettle();

        // Enable cloze mode.
        await tester.tap(find.byKey(const ValueKey('toggle_cloze_btn')));
        await tester.pumpAndSettle();

        // Dictation check button appears on active cue.
        expect(find.byKey(const ValueKey('dictation_check_0')), findsOneWidget);

        // Masked text contains underscores instead of 'confidence.'.
        final maskedFinder = find.textContaining('_____');
        expect(maskedFinder, findsOneWidget);

        // Tap the first blank span to reveal it inline.
        final textWidget = tester.widget<Text>(maskedFinder);
        final root = textWidget.textSpan as TextSpan;
        final blankSpan = root.children!.whereType<TextSpan>().firstWhere(
          (s) => (s.text ?? '').contains('_____'),
        );
        (blankSpan.recognizer! as TapGestureRecognizer).onTap?.call();
        await tester.pumpAndSettle();

        // Open dictation check sheet and submit answers.
        await tester.tap(find.byKey(const ValueKey('dictation_check_0')));
        await tester.pumpAndSettle();
        expect(find.text('听写拼写核对'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('dictation_input_1')),
          'listening',
        );
        await tester.tap(find.byKey(const ValueKey('dictation_submit_btn')));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.check_circle), findsWidgets);
      },
    );

    testWidgets(
      'LibraryPage filter chips switch between builtin, imported, and recent',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        final docsDir = Directory.systemTemp.createTempSync(
          'heartrace_p2_lib_',
        );
        final storage = InMemoryPlaybackStorage();
        addTearDown(() async {
          await db.close();
          if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
        });

        late int importedId;
        await tester.runAsync(() async {
          await db.insertMediaWithLines(
            title: 'Builtin A1',
            audioRelPath: 'media/builtin_a1_1/audio.mp3',
            lines: (_) => const [],
          );
          importedId = await db.insertMediaWithLines(
            title: 'Imported Talk',
            audioRelPath: 'media/999/audio.mp3',
            lines: (_) => const [],
          );
          await storage.recordLastPlayed(importedId, DateTime(2026, 12, 29));
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              docsDirProvider.overrideWith((_) async => docsDir),
              playbackStorageProvider.overrideWithValue(storage),
              favoritesListProvider.overrideWith(
                (_) => Stream.value(const <Favorite>[]),
              ),
            ],
            child: const MaterialApp(home: LibraryPage()),
          ),
        );
        await tester.pumpAndSettle();

        // Default: All shows both items.
        expect(find.text('Builtin A1'), findsOneWidget);
        expect(find.text('Imported Talk'), findsOneWidget);

        // Filter: Builtin.
        await tester.tap(find.byKey(const ValueKey('library_filter_builtin')));
        await tester.pumpAndSettle();
        expect(find.text('Builtin A1'), findsOneWidget);
        expect(find.text('Imported Talk'), findsNothing);

        // Filter: Imported.
        await tester.tap(find.byKey(const ValueKey('library_filter_imported')));
        await tester.pumpAndSettle();
        expect(find.text('Builtin A1'), findsNothing);
        expect(find.text('Imported Talk'), findsOneWidget);

        // Filter: Recent.
        await tester.tap(find.byKey(const ValueKey('library_filter_recent')));
        await tester.pumpAndSettle();
        expect(find.text('Imported Talk'), findsOneWidget);
        expect(find.text('Builtin A1'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
      },
    );

    testWidgets(
      'ImportPage prefills audio, subtitle, and title from shared files',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: ImportPage(
                initialAudio: File('/tmp/bbc_news_today.mp3'),
                initialSubtitle: File('/tmp/bbc_news_today.srt'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('bbc_news_today'), findsOneWidget);
        expect(find.text('bbc_news_today.mp3'), findsOneWidget);
        expect(find.text('bbc_news_today.srt'), findsOneWidget);
      },
    );
  });
}
