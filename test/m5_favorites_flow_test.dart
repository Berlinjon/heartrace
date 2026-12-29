import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/features/favorites/favorites_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  late AppDatabase db;
  late Directory tmpDir;
  late FakeAudioEngine engine;
  late InMemoryPlaybackStorage storage;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    tmpDir = Directory.systemTemp.createTempSync('heartrace_m5_ui');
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

  Future<({int mediaId, String filePath})> seedMedia({
    String title = 'BBC Listening',
  }) async {
    final audioDir = Directory(p.join(tmpDir.path, 'media', '1'))
      ..createSync(recursive: true);
    final file = File(p.join(audioDir.path, 'audio.mp3'))
      ..writeAsStringSync('fake-mp3');

    final id = await db.insertMediaWithLines(
      title: title,
      audioRelPath: 'media/1/audio.mp3',
      lines: (mediaId) => [
        SubtitleLinesCompanion.insert(
          mediaId: mediaId,
          idx: 0,
          startMs: 2000,
          endMs: 6000,
          en: const Value('Consistent habits build fluency.'),
          zh: const Value('持续的习惯造就流利表达。'),
        ),
        SubtitleLinesCompanion.insert(
          mediaId: mediaId,
          idx: 1,
          startMs: 8000,
          endMs: 12000,
          en: const Value('Listening daily sharpens intuition.'),
          zh: const Value('每天精听能够提升语感。'),
        ),
      ],
    );
    return (mediaId: id, filePath: file.path);
  }

  testWidgets('播放页支持行内星标收藏/取消难句，以及点选单词并补充备注收藏生词', (tester) async {
    final seeded = (await tester.runAsync(() => seedMedia()))!;
    final track = PlaybackTrack(
      mediaId: seeded.mediaId,
      title: 'BBC Listening',
      filePath: seeded.filePath,
      cueCount: 2,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => tmpDir),
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(home: PlayerPage(initialTrack: track)),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 点击第 0 句星标收藏难句
    await tester.tap(find.byKey(const ValueKey('fav_star_0')));
    await tester.pumpAndSettle();

    final allFavs = (await tester.runAsync(() => db.watchFavorites().first))!;
    expect(allFavs, hasLength(1));
    expect(allFavs.single.kind, kFavoriteKindSentence);
    expect(allFavs.single.en, 'Consistent habits build fluency.');
    expect(find.byTooltip('取消收藏难句'), findsOneWidget);

    // 2. 点击第 1 句收词按钮，点选单词并填写备注收藏生词
    await tester.tap(find.byKey(const ValueKey('fav_word_1')));
    await tester.pumpAndSettle();

    expect(find.text('点选单词收藏生词'), findsOneWidget);
    await tester.tap(find.text('intuition'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'n. 直觉；语感');
    await tester.tap(find.widgetWithText(FilledButton, '收藏生词'));
    await tester.pumpAndSettle();

    final words = (await tester.runAsync(
      () => db.watchFavorites(kind: kFavoriteKindWord).first,
    ))!;
    expect(words, hasLength(1));
    expect(words.single.word, 'intuition');
    expect(words.single.note, 'n. 直觉；语感');
    expect(words.single.startMs, 8000);
    expect(words.single.zh, '每天精听能够提升语感。');

    // 3. 再次点击第 0 句星标取消难句收藏
    await tester.tap(find.byKey(const ValueKey('fav_star_0')));
    await tester.pumpAndSettle();
    final remainingSentences = (await tester.runAsync(
      () => db.watchFavorites(kind: kFavoriteKindSentence).first,
    ))!;
    expect(remainingSentences, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('收藏页支持难句/生词切换、关键词搜索、删除，以及点击原声回跳播放', (tester) async {
    final seeded = (await tester.runAsync(() async {
      final s = await seedMedia(title: 'Morning Podcast');
      await db.toggleSentenceFavorite(
        mediaId: s.mediaId,
        mediaTitle: 'Morning Podcast',
        startMs: 8000,
        endMs: 12000,
        en: 'Listening daily sharpens intuition.',
        zh: '每天精听能够提升语感。',
      );
      await db.saveWordFavorite(
        mediaId: s.mediaId,
        mediaTitle: 'Morning Podcast',
        startMs: 2000,
        endMs: 6000,
        word: 'fluency',
        en: 'Consistent habits build fluency.',
        zh: '持续的习惯造就流利表达。',
        note: 'n. 流利度',
      );
      return s;
    }))!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => tmpDir),
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: const MaterialApp(home: FavoritesPage()),
      ),
    );
    await tester.pumpAndSettle();

    // 默认在「难句」标签，展示难句
    expect(find.text('Listening daily sharpens intuition.'), findsOneWidget);
    expect(find.text('fluency'), findsNothing);

    // 切到「生词」标签，展示生词与备注
    await tester.tap(find.text('生词'));
    await tester.pumpAndSettle();
    expect(find.text('fluency'), findsOneWidget);
    expect(find.text('n. 流利度'), findsOneWidget);

    // 关键词搜索过滤
    await tester.enterText(find.byType(TextField), '不存在的词');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的收藏'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'fluency');
    await tester.pumpAndSettle();
    final fluencyCard = find.descendant(
      of: find.byType(ListView),
      matching: find.text('fluency'),
    );
    expect(fluencyCard, findsOneWidget);

    // 点击该生词 -> 自动打开播放页并跳转到 startMs = 2000ms 开播
    await tester.tap(fluencyCard);
    await tester.pumpAndSettle();

    expect(find.byType(PlayerPage), findsOneWidget);
    expect(engine.loadedTrack?.mediaId, seeded.mediaId);
    expect(engine.lastInitialPosition, const Duration(milliseconds: 2000));
    expect(engine.currentSnapshot.playing, isTrue);

    // 返回收藏页并删除该生词
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除收藏'));
    await tester.pumpAndSettle();
    final remainingWords = (await tester.runAsync(
      () => db.watchFavorites(kind: kFavoriteKindWord).first,
    ))!;
    expect(remainingWords, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('原音频已删除时，收藏仍可正常浏览，点击回放给出友好提示', (tester) async {
    await tester.runAsync(() async {
      final seeded = await seedMedia(title: 'Removed Show');
      await db.toggleSentenceFavorite(
        mediaId: seeded.mediaId,
        mediaTitle: 'Removed Show',
        startMs: 2000,
        endMs: 6000,
        en: 'Consistent habits build fluency.',
        zh: '持续的习惯造就流利表达。',
      );
      await db.deleteMedia(seeded.mediaId);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => tmpDir),
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: const MaterialApp(home: FavoritesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Consistent habits build fluency.'), findsOneWidget);
    expect(find.text('原音频已删除'), findsOneWidget);

    await tester.tap(find.text('Consistent habits build fluency.'));
    await tester.pumpAndSettle();

    expect(find.textContaining('原音频已删除'), findsWidgets);
    expect(find.byType(PlayerPage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
