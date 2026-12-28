import '../../core/database/app_database.dart';

final RegExp _englishWordPattern = RegExp(r"[A-Za-z]+(?:['’-][A-Za-z]+)*");

/// 从英文句子中提取可选单词列表：
/// 支持缩写（如 `don't`）和连字符词（如 `well-known`），剔除标点并按首次出现顺序忽略大小写去重。
List<String> extractEnglishWords(String sentence) {
  final seen = <String>{};
  final result = <String>[];
  for (final match in _englishWordPattern.allMatches(sentence)) {
    final word = match.group(0)!;
    final key = word.toLowerCase();
    if (seen.add(key)) {
      result.add(word);
    }
  }
  return result;
}

/// 按收藏类别（难句 / 生词）与关键词过滤收藏列表。
/// 关键词同时匹配生词、英文原句、中文译文、自定义备注与来源标题（忽略大小写）。
List<Favorite> filterFavorites(
  List<Favorite> items, {
  required String kind,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final item in items)
      if (item.kind == kind &&
          (q.isEmpty ||
              item.word.toLowerCase().contains(q) ||
              item.en.toLowerCase().contains(q) ||
              item.zh.toLowerCase().contains(q) ||
              item.note.toLowerCase().contains(q) ||
              item.mediaTitle.toLowerCase().contains(q)))
        item,
  ];
}
