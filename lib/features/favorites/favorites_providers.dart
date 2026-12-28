import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../library/library_providers.dart';

/// 收藏数据操作服务（对 `AppDatabase` 的薄封装，便于在界面测试中覆写或直连内存库）。
class FavoritesService {
  const FavoritesService(this._db);

  final AppDatabase _db;

  Future<bool> toggleSentence({
    required int mediaId,
    required String mediaTitle,
    required int startMs,
    required int endMs,
    required String en,
    required String zh,
  }) => _db.toggleSentenceFavorite(
    mediaId: mediaId,
    mediaTitle: mediaTitle,
    startMs: startMs,
    endMs: endMs,
    en: en,
    zh: zh,
  );

  Future<int> saveWord({
    required int mediaId,
    required String mediaTitle,
    required int startMs,
    required int endMs,
    required String word,
    required String en,
    required String zh,
    String note = '',
  }) => _db.saveWordFavorite(
    mediaId: mediaId,
    mediaTitle: mediaTitle,
    startMs: startMs,
    endMs: endMs,
    word: word,
    en: en,
    zh: zh,
    note: note,
  );

  Future<void> remove(int id) => _db.deleteFavorite(id);
}

final favoritesServiceProvider = Provider<FavoritesService>(
  (ref) => FavoritesService(ref.watch(databaseProvider)),
);

/// 全部收藏的实时流（按收藏时间倒序）。
final favoritesListProvider = StreamProvider<List<Favorite>>(
  (ref) => ref.watch(databaseProvider).watchFavorites(),
);

/// 指定音频下已收藏难句的起始时间戳集合（用于字幕列表实时显示星标）。
final favoritedSentenceStartMsProvider = StreamProvider.family<Set<int>, int>(
  (ref, mediaId) => ref
      .watch(databaseProvider)
      .watchSentenceFavoritesForMedia(mediaId)
      .map((rows) => {for (final r in rows) r.startMs}),
);
