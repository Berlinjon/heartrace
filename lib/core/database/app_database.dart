import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// 收藏类型常量。
const String kFavoriteKindSentence = 'sentence';
const String kFavoriteKindWord = 'word';

/// 一条音频资料。音频文件路径存「相对 App 文档目录」的相对路径，
/// 因为 iOS 每次更新后容器的绝对路径可能变化。
class MediaItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get audioRelPath => text()();
  IntColumn get cueCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 一句双语字幕。
class SubtitleLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get mediaId =>
      integer().references(MediaItems, #id, onDelete: KeyAction.cascade)();
  IntColumn get idx => integer()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get en => text().withDefault(const Constant(''))();
  TextColumn get zh => text().withDefault(const Constant(''))();
}

/// 生词与难句收藏表。
/// 原音频删除时通过 `ON DELETE SET NULL` 置空 [mediaId]，保留收藏文本供复习。
class Favorites extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()();
  IntColumn get mediaId => integer().nullable().references(
    MediaItems,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get mediaTitle => text().withDefault(const Constant(''))();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  TextColumn get word => text().withDefault(const Constant(''))();
  TextColumn get en => text().withDefault(const Constant(''))();
  TextColumn get zh => text().withDefault(const Constant(''))();
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 单句发音评分历史表（纯本地存储，原音频删除时级联清理）。
class PronunciationScores extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get mediaId =>
      integer().references(MediaItems, #id, onDelete: KeyAction.cascade)();
  IntColumn get startMs => integer()();
  RealColumn get overallScore => real()();
  RealColumn get accuracyScore => real()();
  RealColumn get fluencyScore => real()();
  RealColumn get completenessScore => real()();
  TextColumn get wordResultsJson => text().withDefault(const Constant('[]'))();
  TextColumn get provider => text().withDefault(const Constant('azure_speech'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 轻量间隔复习排期表（预留 1→3→7→14 天软提醒调度，与评分联动）。
class ReviewSchedules extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get mediaId => integer()
      .unique()
      .references(MediaItems, #id, onDelete: KeyAction.cascade)();
  IntColumn get stage => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextReviewAt => dateTime()();
  RealColumn get lastScore => real().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(
  tables: [
    MediaItems,
    SubtitleLines,
    Favorites,
    PronunciationScores,
    ReviewSchedules,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'heartrace'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(favorites);
      }
      if (from < 3) {
        await m.createTable(pronunciationScores);
        await m.createTable(reviewSchedules);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Stream<List<MediaItem>> watchMedia() =>
      (select(mediaItems)..orderBy([
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
          .watch();

  Future<List<SubtitleLine>> linesFor(int mediaId) =>
      (select(subtitleLines)
            ..where((t) => t.mediaId.equals(mediaId))
            ..orderBy([(t) => OrderingTerm.asc(t.idx)]))
          .get();

  Future<MediaItem?> findMedia(int id) =>
      (select(mediaItems)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// 新增资料及其字幕，返回资料 id。
  Future<int> insertMediaWithLines({
    required String title,
    required String audioRelPath,
    required List<SubtitleLinesCompanion> Function(int mediaId) lines,
  }) {
    return transaction(() async {
      final id = await into(mediaItems).insert(
        MediaItemsCompanion.insert(title: title, audioRelPath: audioRelPath),
      );
      final rows = lines(id);
      await batch((b) => b.insertAll(subtitleLines, rows));
      await (update(mediaItems)..where((t) => t.id.equals(id))).write(
        MediaItemsCompanion(cueCount: Value(rows.length)),
      );
      return id;
    });
  }

  Future<void> deleteMedia(int id) =>
      (delete(mediaItems)..where((t) => t.id.equals(id))).go();

  // ---- 收藏（难句 / 生词） ----

  Stream<List<Favorite>> watchFavorites({String? kind}) {
    final query = select(favorites);
    if (kind != null) {
      query.where((t) => t.kind.equals(kind));
    }
    query.orderBy([
      (t) => OrderingTerm.desc(t.createdAt),
      (t) => OrderingTerm.desc(t.id),
    ]);
    return query.watch();
  }

  Stream<List<Favorite>> watchSentenceFavoritesForMedia(int mediaId) =>
      (select(favorites)
            ..where(
              (t) =>
                  t.mediaId.equals(mediaId) &
                  t.kind.equals(kFavoriteKindSentence),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.startMs)]))
          .watch();

  /// 切换指定句子的收藏状态；返回 `true` 表示已收藏，`false` 表示已取消收藏。
  Future<bool> toggleSentenceFavorite({
    required int mediaId,
    required String mediaTitle,
    required int startMs,
    required int endMs,
    required String en,
    required String zh,
    String note = '',
  }) {
    return transaction(() async {
      final existing =
          await (select(favorites)..where(
                (t) =>
                    t.kind.equals(kFavoriteKindSentence) &
                    t.mediaId.equals(mediaId) &
                    t.startMs.equals(startMs),
              ))
              .getSingleOrNull();
      if (existing != null) {
        await (delete(favorites)..where((t) => t.id.equals(existing.id))).go();
        return false;
      }
      await into(favorites).insert(
        FavoritesCompanion.insert(
          kind: kFavoriteKindSentence,
          mediaId: Value(mediaId),
          mediaTitle: Value(mediaTitle),
          startMs: startMs,
          endMs: endMs,
          en: Value(en),
          zh: Value(zh),
          note: Value(note),
        ),
      );
      return true;
    });
  }

  /// 保存生词收藏；若同一音频同一句已存在相同单词（忽略大小写），更新单词与备注避免重复。
  Future<int> saveWordFavorite({
    required int mediaId,
    required String mediaTitle,
    required int startMs,
    required int endMs,
    required String word,
    required String en,
    required String zh,
    String note = '',
  }) {
    final trimmedWord = word.trim();
    final trimmedNote = note.trim();
    return transaction(() async {
      final candidates =
          await (select(favorites)..where(
                (t) =>
                    t.kind.equals(kFavoriteKindWord) &
                    t.mediaId.equals(mediaId) &
                    t.startMs.equals(startMs),
              ))
              .get();
      for (final item in candidates) {
        if (item.word.toLowerCase() == trimmedWord.toLowerCase()) {
          await (update(favorites)..where((t) => t.id.equals(item.id))).write(
            FavoritesCompanion(
              word: Value(trimmedWord),
              note: Value(trimmedNote),
            ),
          );
          return item.id;
        }
      }
      return into(favorites).insert(
        FavoritesCompanion.insert(
          kind: kFavoriteKindWord,
          mediaId: Value(mediaId),
          mediaTitle: Value(mediaTitle),
          startMs: startMs,
          endMs: endMs,
          word: Value(trimmedWord),
          en: Value(en),
          zh: Value(zh),
          note: Value(trimmedNote),
        ),
      );
    });
  }

  Future<void> deleteFavorite(int id) =>
      (delete(favorites)..where((t) => t.id.equals(id))).go();

  // ---- 发音评分与轻量复习排期 ----

  Future<int> savePronunciationScore({
    required int mediaId,
    required int startMs,
    required double overallScore,
    required double accuracyScore,
    required double fluencyScore,
    required double completenessScore,
    String wordResultsJson = '[]',
    String provider = 'azure_speech',
  }) => into(pronunciationScores).insert(
    PronunciationScoresCompanion.insert(
      mediaId: mediaId,
      startMs: startMs,
      overallScore: overallScore,
      accuracyScore: accuracyScore,
      fluencyScore: fluencyScore,
      completenessScore: completenessScore,
      wordResultsJson: Value(wordResultsJson),
      provider: Value(provider),
    ),
  );

  Stream<List<PronunciationScore>> watchPronunciationScoresForMedia(
    int mediaId,
  ) => (select(pronunciationScores)
        ..where((t) => t.mediaId.equals(mediaId))
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
      .watch();

  Future<void> upsertReviewSchedule({
    required int mediaId,
    required int stage,
    required DateTime nextReviewAt,
    double? lastScore,
  }) {
    return transaction(() async {
      final existing = await findReviewSchedule(mediaId);
      if (existing != null) {
        await (update(
          reviewSchedules,
        )..where((t) => t.id.equals(existing.id))).write(
          ReviewSchedulesCompanion(
            stage: Value(stage),
            nextReviewAt: Value(nextReviewAt),
            lastScore: Value(lastScore),
            updatedAt: Value(DateTime.now()),
          ),
        );
      } else {
        await into(reviewSchedules).insert(
          ReviewSchedulesCompanion.insert(
            mediaId: mediaId,
            stage: Value(stage),
            nextReviewAt: nextReviewAt,
            lastScore: Value(lastScore),
          ),
        );
      }
    });
  }

  Future<ReviewSchedule?> findReviewSchedule(int mediaId) =>
      (select(reviewSchedules)..where((t) => t.mediaId.equals(mediaId)))
          .getSingleOrNull();

  Stream<List<ReviewSchedule>> watchDueReviewSchedules(DateTime now) =>
      (select(reviewSchedules)
            ..where((t) => t.nextReviewAt.isSmallerOrEqualValue(now))
            ..orderBy([(t) => OrderingTerm.asc(t.nextReviewAt)]))
          .watch();
}
