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

/// 字幕行拆分后的片段（单词或空白分隔符），保留原始文本以便精确还原渲染。
class SubtitleToken {
  const SubtitleToken({required this.text, required this.isWord});

  final String text;
  final bool isWord;
}

final RegExp _tokenPattern = RegExp(r'\S+|\s+');
final RegExp _alnumPattern = RegExp(r'[A-Za-z0-9]');
final RegExp _pausePunctPattern = RegExp(r'[,;:—–-]');

/// 将英文句子按单词与空白拆分为 [SubtitleToken] 列表。
///
/// 纯空白或空字符串返回空列表；非空文本拼接所有 `token.text` 与原字符串完全一致。
List<SubtitleToken> tokenizeSubtitleLine(String text) {
  if (text.trim().isEmpty) return const [];
  return [
    for (final m in _tokenPattern.allMatches(text))
      SubtitleToken(text: m.group(0)!, isWord: m.group(0)!.trim().isNotEmpty),
  ];
}

double _wordWeight(String word) {
  final letters = _alnumPattern.allMatches(word).length;
  final base = (letters > 0 ? letters : 1).toDouble();
  final hasPausePunct = _pausePunctPattern.hasMatch(word);
  return hasPausePunct ? base + 1.5 : base;
}

/// 根据当前播放进度在 [cue] 时间区间内的占比及词长权重，估算当前朗读单词索引。
///
/// 返回的索引仅计入 `isWord == true` 的词（0-based）：
/// - 文本无词、时间区间无效或早于 `cue.startMs` 返回 `-1`；
/// - 到达或超过 `cue.endMs` 返回最后一个词的索引。
int findActiveWordIndex(TimedSubtitle cue, int positionMs) {
  if (cue.endMs <= cue.startMs || positionMs < cue.startMs) return -1;
  final words = tokenizeSubtitleLine(cue.en)
      .where((t) => t.isWord)
      .map((t) => t.text)
      .toList(growable: false);
  if (words.isEmpty) return -1;
  if (positionMs >= cue.endMs) return words.length - 1;

  final weights = [for (final w in words) _wordWeight(w)];
  final totalWeight = weights.fold<double>(0, (sum, w) => sum + w);
  final progress = ((positionMs - cue.startMs) / (cue.endMs - cue.startMs))
      .clamp(0.0, 1.0);
  final target = progress * totalWeight;

  var cumulative = 0.0;
  for (var i = 0; i < weights.length; i++) {
    cumulative += weights[i];
    if (target < cumulative) return i;
  }
  return words.length - 1;
}

final RegExp _englishCorePattern = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");

const Set<String> _clozeStopWords = {
  'about',
  'after',
  'again',
  'also',
  'been',
  'before',
  'being',
  'could',
  'does',
  'down',
  'each',
  'even',
  'from',
  'have',
  'here',
  'into',
  'just',
  'like',
  'more',
  'most',
  'much',
  'only',
  'other',
  'over',
  'some',
  'such',
  'than',
  'that',
  'their',
  'them',
  'then',
  'there',
  'these',
  'they',
  'this',
  'those',
  'through',
  'very',
  'want',
  'well',
  'were',
  'what',
  'when',
  'where',
  'which',
  'while',
  'will',
  'with',
  'would',
  'your',
};

/// 提取英文词干（去除前后标点）；无英文字母时返回空字符串。
String extractCoreEnglishWord(String tokenText) {
  final match = _englishCorePattern.firstMatch(tokenText);
  return match?.group(0) ?? '';
}

/// 确定性地从句子分词结果中挑选待挖空的关键词索引（仅计入 `isWord == true` 的词，0-based）。
///
/// 优先选择长度 >= 4 且不在常见虚词表中的实词，每句最多挖空 3 个词（约占 30%）。
Set<int> selectClozeWordIndices(List<SubtitleToken> tokens) {
  final wordEntries = <({int wordIdx, String core})>[];
  var wordCursor = 0;
  for (final token in tokens) {
    if (!token.isWord) continue;
    final idx = wordCursor++;
    final core = extractCoreEnglishWord(token.text);
    if (core.length >= 4 && !_clozeStopWords.contains(core.toLowerCase())) {
      wordEntries.add((wordIdx: idx, core: core));
    }
  }
  if (wordCursor < 3 || wordEntries.isEmpty) return const {};

  final targetCount = (wordCursor * 0.3).ceil().clamp(1, 3);
  final ranked = List.of(wordEntries)
    ..sort((a, b) {
      final lenCmp = b.core.length.compareTo(a.core.length);
      return lenCmp != 0 ? lenCmp : a.wordIdx.compareTo(b.wordIdx);
    });
  return {for (final entry in ranked.take(targetCount)) entry.wordIdx};
}

/// 将待挖空单词的字母部分替换为下划线占位，保留前后标点（如 `listening.` -> `_____.`）。
String maskClozeWord(String rawWord) {
  final match = _englishCorePattern.firstMatch(rawWord);
  if (match == null) return '_____';
  final prefix = rawWord.substring(0, match.start);
  final suffix = rawWord.substring(match.end);
  return '${prefix}_____$suffix';
}

/// 判断用户听写输入与原词是否匹配（忽略大小写与外围标点）。
bool matchesDictationAnswer(String input, String expectedToken) {
  final cleanInput = extractCoreEnglishWord(input.trim()).toLowerCase();
  final cleanExpected = extractCoreEnglishWord(expectedToken).toLowerCase();
  if (cleanInput.isEmpty || cleanExpected.isEmpty) return false;
  return cleanInput == cleanExpected;
}
