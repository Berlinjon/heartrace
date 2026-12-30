import 'dart:io';

import 'package:drift/drift.dart'
    show OpeningDetails, QueryExecutor, QueryExecutorUser;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heartrace/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('难句收藏支持一键切换、去重与实时监听', () async {
    final mediaId = await db.insertMediaWithLines(
      title: 'Lesson 1',
      audioRelPath: 'media/1/audio.mp3',
      lines: (_) => const [],
    );

    final added = await db.toggleSentenceFavorite(
      mediaId: mediaId,
      mediaTitle: 'Lesson 1',
      startMs: 4000,
      endMs: 8000,
      en: 'Keep going.',
      zh: '继续加油。',
    );
    expect(added, isTrue);

    final list1 = await db.watchFavorites().first;
    expect(list1, hasLength(1));
    expect(list1.single.kind, 'sentence');
    expect(list1.single.en, 'Keep going.');
    expect(list1.single.zh, '继续加油。');

    final perMedia = await db.watchSentenceFavoritesForMedia(mediaId).first;
    expect(perMedia.map((e) => e.startMs), [4000]);

    // 再次切换应取消收藏
    final removed = await db.toggleSentenceFavorite(
      mediaId: mediaId,
      mediaTitle: 'Lesson 1',
      startMs: 4000,
      endMs: 8000,
      en: 'Keep going.',
      zh: '继续加油。',
    );
    expect(removed, isFalse);
    expect(await db.watchFavorites().first, isEmpty);
  });

  test('生词收藏保存原句、时间戳与自定义备注，同一位置同词更新备注不重复', () async {
    final mediaId = await db.insertMediaWithLines(
      title: 'BBC Talk',
      audioRelPath: 'media/2/audio.mp3',
      lines: (_) => const [],
    );

    await db.saveWordFavorite(
      mediaId: mediaId,
      mediaTitle: 'BBC Talk',
      startMs: 12000,
      endMs: 16000,
      word: 'resilient',
      en: 'People are remarkably resilient.',
      zh: '人们有着惊人的韧性。',
      note: 'adj. 有韧性的',
    );

    // 同位置同词（忽略大小写）更新备注
    await db.saveWordFavorite(
      mediaId: mediaId,
      mediaTitle: 'BBC Talk',
      startMs: 12000,
      endMs: 16000,
      word: 'Resilient',
      en: 'People are remarkably resilient.',
      zh: '人们有着惊人的韧性。',
      note: 'adj. 有弹性的；有韧性的',
    );

    final list = await db.watchFavorites(kind: 'word').first;
    expect(list, hasLength(1));
    expect(list.single.word, 'Resilient');
    expect(list.single.note, 'adj. 有弹性的；有韧性的');
    expect(list.single.mediaTitle, 'BBC Talk');

    await db.deleteFavorite(list.single.id);
    expect(await db.watchFavorites().first, isEmpty);
  });

  test('删除原音频时保留收藏文本，仅将 mediaId 置空供友好提示', () async {
    final mediaId = await db.insertMediaWithLines(
      title: 'Old Episode',
      audioRelPath: 'media/3/audio.mp3',
      lines: (_) => const [],
    );

    await db.toggleSentenceFavorite(
      mediaId: mediaId,
      mediaTitle: 'Old Episode',
      startMs: 2000,
      endMs: 5000,
      en: 'Time flies.',
      zh: '光阴似箭。',
    );

    await db.deleteMedia(mediaId);

    expect(await db.findMedia(mediaId), isNull);
    final favs = await db.watchFavorites().first;
    expect(favs, hasLength(1));
    expect(favs.single.mediaId, isNull);
    expect(favs.single.mediaTitle, 'Old Episode');
    expect(favs.single.en, 'Time flies.');
    expect(favs.single.zh, '光阴似箭。');
  });

  test('schemaVersion 从 1 升级到 3 时自动创建 favorites 与新表且保留原有数据', () async {
    await db.close();
    final tmp = await Directory.systemTemp.createTemp('heartrace_mig');
    addTearDown(() => tmp.delete(recursive: true));
    final dbFile = File(p.join(tmp.path, 'legacy.sqlite'));

    // 手工构造 v1 数据库（仅有 media_items 与 subtitle_lines）
    final legacy = NativeDatabase(
      dbFile,
      setup: (rawDb) {
        rawDb.execute('''
          CREATE TABLE media_items (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            audio_rel_path TEXT NOT NULL,
            cue_count INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER))
          );
        ''');
        rawDb.execute('''
          CREATE TABLE subtitle_lines (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            media_id INTEGER NOT NULL REFERENCES media_items(id) ON DELETE CASCADE,
            idx INTEGER NOT NULL,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL,
            en TEXT NOT NULL DEFAULT '',
            zh TEXT NOT NULL DEFAULT ''
          );
        ''');
        rawDb.execute(
          "INSERT INTO media_items (id, title, audio_rel_path, cue_count) VALUES (1, 'V1 Track', 'media/1/a.mp3', 0);",
        );
        rawDb.execute('PRAGMA user_version = 1;');
      },
    );
    await legacy.ensureOpen(_NoopUser());
    await legacy.close();

    // 以新版本 AppDatabase（schemaVersion = 3）打开
    final upgraded = AppDatabase(NativeDatabase(dbFile));
    addTearDown(upgraded.close);

    expect(upgraded.schemaVersion, 3);
    final versionRow = await upgraded
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(versionRow.data.values.single, 3);

    final tableRows = await upgraded
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
        )
        .get();
    final tableNames = tableRows.map((row) => row.read<String>('name')).toSet();
    expect(
      tableNames,
      containsAll([
        'media_items',
        'subtitle_lines',
        'favorites',
        'pronunciation_scores',
        'review_schedules',
      ]),
    );

    final existing = await upgraded.findMedia(1);
    expect(existing?.title, 'V1 Track');

    await upgraded.toggleSentenceFavorite(
      mediaId: 1,
      mediaTitle: 'V1 Track',
      startMs: 500,
      endMs: 2500,
      en: 'Migrated sentence.',
      zh: '迁移后的句子。',
    );
    final favs = await upgraded.watchFavorites().first;
    expect(favs, hasLength(1));
    expect(favs.single.en, 'Migrated sentence.');

    await upgraded.savePronunciationScore(
      mediaId: 1,
      startMs: 500,
      overallScore: 86,
      accuracyScore: 88,
      fluencyScore: 84,
      completenessScore: 90,
    );
    final scores = await upgraded.watchPronunciationScoresForMedia(1).first;
    expect(scores, hasLength(1));
    expect(scores.single.overallScore, 86);

    await upgraded.upsertReviewSchedule(
      mediaId: 1,
      stage: 1,
      nextReviewAt: DateTime.now().subtract(const Duration(minutes: 1)),
      lastScore: 86,
    );
    final due = await upgraded.watchDueReviewSchedules(DateTime.now()).first;
    expect(due, hasLength(1));
    expect(due.single.mediaId, 1);
    expect(due.single.stage, 1);
  });
}

class _NoopUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
