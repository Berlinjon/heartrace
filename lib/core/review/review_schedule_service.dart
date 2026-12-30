import '../database/app_database.dart';

/// 轻量间隔复习周期（天）：1 → 3 → 7 → 14 天。
const List<int> kReviewIntervalDays = [1, 3, 7, 14];

/// 发音评估触发复练重置的分数阈值。
const double kReviewResetScoreThreshold = 70.0;

/// 返回指定复习阶段对应的间隔天数。
int reviewIntervalDaysForStage(int stage) {
  final idx = stage.clamp(0, kReviewIntervalDays.length - 1);
  return kReviewIntervalDays[idx];
}

/// 返回复习阶段的中文标签（如 `第 1 轮 · 1天后`）。
String reviewStageLabel(int stage) {
  final days = reviewIntervalDaysForStage(stage);
  return '间隔 $days 天';
}

/// 到期待复习条目（将排期与资料库音频关联）。
class DueReviewItem {
  const DueReviewItem({required this.schedule, required this.media});

  final ReviewSchedule schedule;
  final MediaItem media;
}

/// 轻量间隔复习调度服务：基于本地 `ReviewSchedules` 表驱动 1→3→7→14 天软提醒。
class ReviewScheduleService {
  const ReviewScheduleService(this._db);

  final AppDatabase _db;

  /// 根据单句发音评分更新该篇音频的下次复习排期：
  /// - 得分低于 70：重置至第 0 阶段（1 天后复练）；
  /// - 得分 >= 70：若尚未建档则从第 0 阶段起步，否则推进至下一阶段。
  Future<void> recordPronunciationResult({
    required int mediaId,
    required double score,
    DateTime? now,
  }) async {
    final base = now ?? DateTime.now();
    final existing = await _db.findReviewSchedule(mediaId);
    final int nextStage;
    if (score < kReviewResetScoreThreshold) {
      nextStage = 0;
    } else if (existing == null) {
      nextStage = 0;
    } else {
      nextStage = (existing.stage + 1).clamp(0, kReviewIntervalDays.length - 1);
    }
    final nextAt = base.add(
      Duration(days: reviewIntervalDaysForStage(nextStage)),
    );
    await _db.upsertReviewSchedule(
      mediaId: mediaId,
      stage: nextStage,
      nextReviewAt: nextAt,
      lastScore: score,
    );
  }

  /// 为新完成精听的音频建立首次复习排期（若已存在则不覆盖）。
  Future<void> scheduleInitialIfAbsent({
    required int mediaId,
    DateTime? now,
  }) async {
    final existing = await _db.findReviewSchedule(mediaId);
    if (existing != null) return;
    final base = now ?? DateTime.now();
    await _db.upsertReviewSchedule(
      mediaId: mediaId,
      stage: 0,
      nextReviewAt: base.add(Duration(days: reviewIntervalDaysForStage(0))),
    );
  }

  /// 标记一条待复习音频已完成本轮复习，推进至下一周期（1→3→7→14 天）。
  Future<int> markReviewed({
    required int mediaId,
    int? currentStage,
    DateTime? now,
  }) async {
    final base = now ?? DateTime.now();
    final existing = await _db.findReviewSchedule(mediaId);
    final prevStage = currentStage ?? existing?.stage ?? 0;
    final nextStage = (prevStage + 1).clamp(0, kReviewIntervalDays.length - 1);
    final nextDays = reviewIntervalDaysForStage(nextStage);
    await _db.upsertReviewSchedule(
      mediaId: mediaId,
      stage: nextStage,
      nextReviewAt: base.add(Duration(days: nextDays)),
      lastScore: existing?.lastScore,
    );
    return nextDays;
  }
}
