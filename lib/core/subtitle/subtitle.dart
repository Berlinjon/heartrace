/// 一条原始字幕（解析自单个字幕文件）。
class SubtitleCue {
  const SubtitleCue({
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int startMs;
  final int endMs;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is SubtitleCue &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.text == text;

  @override
  int get hashCode => Object.hash(startMs, endMs, text);

  @override
  String toString() => 'SubtitleCue($startMs-$endMs, $text)';
}

/// 一句双语字幕：英文 + 中文（任一可为空）。
class BilingualCue {
  const BilingualCue({
    required this.startMs,
    required this.endMs,
    this.en = '',
    this.zh = '',
  });

  final int startMs;
  final int endMs;
  final String en;
  final String zh;

  @override
  bool operator ==(Object other) =>
      other is BilingualCue &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.en == en &&
      other.zh == zh;

  @override
  int get hashCode => Object.hash(startMs, endMs, en, zh);

  @override
  String toString() => 'BilingualCue($startMs-$endMs, $en | $zh)';
}

/// 自动识别格式并解析字幕文本。
List<SubtitleCue> parseSubtitle(String content) {
  final text = content
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final trimmed = text.trimLeft();
  if (trimmed.startsWith('WEBVTT')) return _parseTimed(text);
  if (!text.contains('-->') &&
      RegExp(r'^\[\d+:\d+(?:[.:]\d+)?\]', multiLine: true).hasMatch(text)) {
    return _parseLrc(text);
  }
  return _parseTimed(text);
}

// SRT 与 VTT 的时间行：00:00:01,000 --> 00:00:02,500 （VTT 可省略小时、用 . 分隔毫秒）
final RegExp _timeLine = RegExp(
  r'(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})',
);

int _ms(String? h, String m, String s, String frac) {
  final ms = int.parse(frac.padRight(3, '0'));
  return (int.tryParse(h ?? '') ?? 0) * 3600000 +
      int.parse(m) * 60000 +
      int.parse(s) * 1000 +
      ms;
}

String _stripTags(String s) => s
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
    .trim();

List<SubtitleCue> _parseTimed(String text) {
  final cues = <SubtitleCue>[];
  final blocks = text.split(RegExp(r'\n{2,}'));
  for (final block in blocks) {
    final lines = block.split('\n');
    final i = lines.indexWhere(_timeLine.hasMatch);
    if (i < 0) continue;
    final m = _timeLine.firstMatch(lines[i])!;
    final body = lines
        .sublist(i + 1)
        .map(_stripTags)
        .where((l) => l.isNotEmpty)
        .join('\n');
    if (body.isEmpty) continue;
    cues.add(
      SubtitleCue(
        startMs: _ms(m[1], m[2]!, m[3]!, m[4]!),
        endMs: _ms(m[5], m[6]!, m[7]!, m[8]!),
        text: body,
      ),
    );
  }
  cues.sort((a, b) => a.startMs.compareTo(b.startMs));
  return cues;
}

List<SubtitleCue> _parseLrc(String text) {
  final tag = RegExp(r'\[(\d+):(\d+)(?:[.:](\d+))?\]');
  final entries = <(int, String)>[];
  for (final line in text.split('\n')) {
    final tags = tag.allMatches(line).toList();
    if (tags.isEmpty) continue;
    final body = _stripTags(line.substring(tags.last.end));
    for (final t in tags) {
      final frac = (t[3] ?? '0').padRight(3, '0').substring(0, 3);
      entries.add((
        int.parse(t[1]!) * 60000 + int.parse(t[2]!) * 1000 + int.parse(frac),
        body,
      ));
    }
  }
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  final cues = <SubtitleCue>[];
  for (var i = 0; i < entries.length; i++) {
    final (start, body) = entries[i];
    if (body.isEmpty) continue;
    final end = i + 1 < entries.length ? entries[i + 1].$1 : start + 5000;
    cues.add(SubtitleCue(startMs: start, endMs: end, text: body));
  }
  return cues;
}

bool _hasCjk(String s) => RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF]').hasMatch(s);

/// 单文件双语字幕：每条字幕内含多行，含汉字的行归中文，其余归英文。
List<BilingualCue> splitBilingual(List<SubtitleCue> cues) {
  return cues.map((c) {
    final en = <String>[];
    final zh = <String>[];
    for (final line in c.text.split('\n')) {
      (_hasCjk(line) ? zh : en).add(line.trim());
    }
    return BilingualCue(
      startMs: c.startMs,
      endMs: c.endMs,
      en: en.join(' '),
      zh: zh.join(' '),
    );
  }).toList();
}

/// 英文、中文各一个文件：以英文时间轴为准，把重叠时间最长的中文并入。
List<BilingualCue> mergeBilingual(
  List<SubtitleCue> english,
  List<SubtitleCue> chinese,
) {
  return english.map((e) {
    SubtitleCue? best;
    var bestOverlap = 0;
    for (final z in chinese) {
      final overlap =
          (e.endMs < z.endMs ? e.endMs : z.endMs) -
          (e.startMs > z.startMs ? e.startMs : z.startMs);
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        best = z;
      }
    }
    return BilingualCue(
      startMs: e.startMs,
      endMs: e.endMs,
      en: e.text.replaceAll('\n', ' '),
      zh: best?.text.replaceAll('\n', ' ') ?? '',
    );
  }).toList();
}
