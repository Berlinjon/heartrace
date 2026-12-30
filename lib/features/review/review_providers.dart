import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/review/review_schedule_service.dart';
import '../library/library_providers.dart';

final reviewScheduleServiceProvider = Provider<ReviewScheduleService>(
  (ref) => ReviewScheduleService(ref.watch(databaseProvider)),
);

/// 实时监听当前到期的复习排期列表。
final dueReviewSchedulesProvider = StreamProvider<List<ReviewSchedule>>((ref) {
  final db = ref.watch(databaseProvider);
  // 留 1 分钟余量，避免边界毫秒导致刚到期条目延后显示。
  final cutoff = DateTime.now().add(const Duration(minutes: 1));
  return db.watchDueReviewSchedules(cutoff);
});

/// 今日待复习列表（关联资料库音频元数据，过滤已删除音频）。
/// 资料库为空时提前返回，避免无意义订阅数据库。
final dueReviewItemsProvider = Provider<List<DueReviewItem>>((ref) {
  final mediaList =
      ref.watch(mediaListProvider).asData?.value ?? const <MediaItem>[];
  if (mediaList.isEmpty) {
    return const <DueReviewItem>[];
  }
  final schedules =
      ref.watch(dueReviewSchedulesProvider).asData?.value ??
      const <ReviewSchedule>[];
  if (schedules.isEmpty) {
    return const <DueReviewItem>[];
  }
  final mediaById = {for (final m in mediaList) m.id: m};
  final items = <DueReviewItem>[];
  for (final s in schedules) {
    final media = mediaById[s.mediaId];
    if (media != null) {
      items.add(DueReviewItem(schedule: s, media: media));
    }
  }
  return items;
});
