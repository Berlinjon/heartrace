import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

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

@DriftDatabase(tables: [MediaItems, SubtitleLines])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'tingjian'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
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
}
