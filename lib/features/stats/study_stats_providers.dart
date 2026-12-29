import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/stats/study_stats.dart';

/// 本地学习统计存储 Provider（运行时在 `main.dart` 中覆写为 SharedPreferences 实现）。
final studyStatsStorageProvider = Provider<StudyStatsStorage>(
  (ref) => InMemoryStudyStatsStorage(),
);

/// 本地学习统计控制器：累加收听时长并自动更新连续学习天数。
class StudyStatsController extends Notifier<StudyStats> {
  late StudyStatsStorage _storage;

  @override
  StudyStats build() {
    _storage = ref.watch(studyStatsStorageProvider);
    return _storage.loadSync();
  }

  Future<void> recordListeningSeconds(int seconds, {DateTime? now}) async {
    if (seconds <= 0) return;
    final next = state.addListeningSeconds(seconds, now: now);
    state = next;
    await _storage.save(next);
  }
}

final studyStatsProvider = NotifierProvider<StudyStatsController, StudyStats>(
  StudyStatsController.new,
);
