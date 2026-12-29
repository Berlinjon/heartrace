import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/database/app_database.dart';
import '../player/player_providers.dart';
import 'builtin_materials.dart';
import 'import_service.dart';
import 'sample_data.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final docsDirProvider = FutureProvider<Directory>(
  (ref) => getApplicationDocumentsDirectory(),
);

final importServiceProvider = FutureProvider<ImportService>((ref) async {
  final dir = await ref.watch(docsDirProvider.future);
  return ImportService(db: ref.watch(databaseProvider), docsDir: dir);
});

final sampleDataServiceProvider = FutureProvider<SampleDataService>((
  ref,
) async {
  final dir = await ref.watch(docsDirProvider.future);
  return SampleDataService(db: ref.watch(databaseProvider), docsDir: dir);
});

final builtinMaterialsServiceProvider = FutureProvider<BuiltinMaterialsService>(
  (ref) async {
    final dir = await ref.watch(docsDirProvider.future);
    return BuiltinMaterialsService(
      db: ref.watch(databaseProvider),
      docsDir: dir,
    );
  },
);

final mediaListProvider = StreamProvider<List<MediaItem>>(
  (ref) => ref.watch(databaseProvider).watchMedia(),
);

/// 各音频最近播放时间戳映射（`mediaId -> epochMs`），用于资料库「最近播放」筛选。
final recentPlayedTimestampsProvider = FutureProvider<Map<int, int>>((
  ref,
) async {
  ref.watch(mediaListProvider);
  ref.watch(playerControllerProvider.select((s) => s.currentTrack?.mediaId));
  return ref.watch(playbackStorageProvider).loadLastPlayedTimestamps();
});
