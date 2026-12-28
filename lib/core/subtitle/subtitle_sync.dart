/// 字幕显示模式：支持中英双语、仅英文、仅中文，并为 M4 一键盲听预留隐藏状态。
enum SubtitleDisplayMode {
  bilingual('bilingual', '中英双语'),
  englishOnly('english_only', '仅英文'),
  chineseOnly('chinese_only', '仅中文'),
  hidden('hidden', '盲听');

  const SubtitleDisplayMode(this.storageKey, this.label);

  final String storageKey;
  final String label;

  bool get showsEnglish => this == bilingual || this == englishOnly;

  bool get showsChinese => this == bilingual || this == chineseOnly;

  bool get isHidden => this == hidden;

  static SubtitleDisplayMode fromStorageKey(String? raw) {
    for (final mode in values) {
      if (mode.storageKey == raw) return mode;
    }
    return SubtitleDisplayMode.bilingual;
  }
}

/// 供播放同步与 UI 展示使用的时间轴双语字幕条目（与底层数据库表模型解耦）。
class TimedSubtitle {
  const TimedSubtitle({
    required this.idx,
    required this.startMs,
    required this.endMs,
    this.en = '',
    this.zh = '',
  });

  final int idx;
  final int startMs;
  final int endMs;
  final String en;
  final String zh;

  Duration get start => Duration(milliseconds: startMs);

  Duration get end => Duration(milliseconds: endMs);

  @override
  bool operator ==(Object other) =>
      other is TimedSubtitle &&
      other.idx == idx &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.en == en &&
      other.zh == zh;

  @override
  int get hashCode => Object.hash(idx, startMs, endMs, en, zh);
}

/// 使用二分查找（O(log n)）定位 [positionMs] 对应的当前字幕索引。
///
/// 约定 [cues] 已按 `startMs` 升序排列：
/// - 空列表或早于第一句起始时间返回 `-1`；
/// - 命中某句或处于两句之间的短暂停顿时，返回最后一个满足 `startMs <= positionMs` 的索引，
///   避免句间停顿导致高亮频繁闪烁。
int findActiveCueIndex(List<TimedSubtitle> cues, int positionMs) {
  if (cues.isEmpty || positionMs < cues.first.startMs) return -1;

  var low = 0;
  var high = cues.length - 1;
  var result = -1;
  while (low <= high) {
    final mid = low + ((high - low) >> 1);
    if (cues[mid].startMs <= positionMs) {
      result = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return result;
}
