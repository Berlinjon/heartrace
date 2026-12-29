import 'package:shared_preferences/shared_preferences.dart';

/// 本地学习统计数据（纯离线保存，无需账号）。
class StudyStats {
  const StudyStats({
    this.todaySeconds = 0,
    this.totalSeconds = 0,
    this.streakDays = 0,
    this.lastStudyDate,
  });

  final int todaySeconds;
  final int totalSeconds;
  final int streakDays;

  /// 最近一次学习的本地日期，格式 `YYYY-MM-DD`。
  final String? lastStudyDate;

  /// 结合当前日期返回今日有效已听秒数（跨天后未学习则返回 0）。
  int effectiveTodaySeconds({DateTime? now}) {
    final today = formatStudyDate(now ?? DateTime.now());
    return lastStudyDate == today ? todaySeconds : 0;
  }

  /// 结合当前日期返回当前连续学习天数（超过 1 天未学习则归零）。
  int effectiveStreakDays({DateTime? now}) {
    if (lastStudyDate == null || streakDays <= 0) return 0;
    final current = now ?? DateTime.now();
    final today = formatStudyDate(current);
    final yesterday = formatStudyDate(
      DateTime(current.year, current.month, current.day - 1),
    );
    if (lastStudyDate == today || lastStudyDate == yesterday) {
      return streakDays;
    }
    return 0;
  }

  /// 累加 [seconds] 秒有效收听时长，并自动维护跨天清零与连续练习天数。
  StudyStats addListeningSeconds(int seconds, {DateTime? now}) {
    if (seconds <= 0) return this;
    final current = now ?? DateTime.now();
    final today = formatStudyDate(current);
    final yesterday = formatStudyDate(
      DateTime(current.year, current.month, current.day - 1),
    );

    final int nextToday;
    final int nextStreak;
    if (lastStudyDate == today) {
      nextToday = todaySeconds + seconds;
      nextStreak = streakDays > 0 ? streakDays : 1;
    } else if (lastStudyDate == yesterday) {
      nextToday = seconds;
      nextStreak = (streakDays > 0 ? streakDays : 0) + 1;
    } else {
      nextToday = seconds;
      nextStreak = 1;
    }

    return StudyStats(
      todaySeconds: nextToday,
      totalSeconds: totalSeconds + seconds,
      streakDays: nextStreak,
      lastStudyDate: today,
    );
  }
}

/// 将本地日期格式化为 `YYYY-MM-DD`。
String formatStudyDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 将收听秒数格式化为简洁中文展示，如 `0 分钟`、`<1 分钟`、`12 分钟`、`1 小时 15 分`。
String formatStudyDuration(int seconds) {
  if (seconds <= 0) return '0 分钟';
  if (seconds < 60) return '<1 分钟';
  final totalMinutes = seconds ~/ 60;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '$minutes 分钟';
  if (minutes == 0) return '$hours 小时';
  return '$hours 小时 $minutes 分';
}

/// 学习统计持久化接口。
abstract class StudyStatsStorage {
  StudyStats loadSync();

  Future<void> save(StudyStats stats);
}

/// 基于 SharedPreferences 的本地学习统计存储。
class SharedPreferencesStudyStatsStorage implements StudyStatsStorage {
  SharedPreferencesStudyStatsStorage(this._prefs);

  final SharedPreferences _prefs;

  static const _todaySecondsKey = 'study_stats_today_seconds';
  static const _totalSecondsKey = 'study_stats_total_seconds';
  static const _streakDaysKey = 'study_stats_streak_days';
  static const _lastStudyDateKey = 'study_stats_last_date';

  @override
  StudyStats loadSync() {
    final today = _prefs.getInt(_todaySecondsKey) ?? 0;
    final total = _prefs.getInt(_totalSecondsKey) ?? 0;
    final streak = _prefs.getInt(_streakDaysKey) ?? 0;
    final lastDate = _prefs.getString(_lastStudyDateKey);
    return StudyStats(
      todaySeconds: today < 0 ? 0 : today,
      totalSeconds: total < 0 ? 0 : total,
      streakDays: streak < 0 ? 0 : streak,
      lastStudyDate: lastDate,
    );
  }

  @override
  Future<void> save(StudyStats stats) async {
    await _prefs.setInt(_todaySecondsKey, stats.todaySeconds);
    await _prefs.setInt(_totalSecondsKey, stats.totalSeconds);
    await _prefs.setInt(_streakDaysKey, stats.streakDays);
    if (stats.lastStudyDate == null) {
      await _prefs.remove(_lastStudyDateKey);
    } else {
      await _prefs.setString(_lastStudyDateKey, stats.lastStudyDate!);
    }
  }
}

/// 内存学习统计存储（供测试与降级场景使用）。
class InMemoryStudyStatsStorage implements StudyStatsStorage {
  InMemoryStudyStatsStorage([StudyStats initial = const StudyStats()])
    : _stats = initial;

  StudyStats _stats;

  @override
  StudyStats loadSync() => _stats;

  @override
  Future<void> save(StudyStats stats) async {
    _stats = stats;
  }
}
