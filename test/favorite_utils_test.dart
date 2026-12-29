import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/features/favorites/favorite_utils.dart';

void main() {
  group('extractEnglishWords', () {
    test('提取英文单词，支持缩写与连字符，剔除标点并忽略大小写去重', () {
      final words = extractEnglishWords(
        '"Well-known habits don\'t form overnight; habits take 100% effort!"',
      );
      expect(words, [
        'Well-known',
        'habits',
        "don't",
        'form',
        'overnight',
        'take',
        'effort',
      ]);
    });

    test('纯中文或空文本返回空列表', () {
      expect(extractEnglishWords(''), isEmpty);
      expect(extractEnglishWords('纯中文句子，没有英文单词 123'), isEmpty);
    });
  });

  group('filterFavorites', () {
    final now = DateTime(2026, 12, 28);
    final items = [
      Favorite(
        id: 1,
        kind: kFavoriteKindSentence,
        mediaId: 10,
        mediaTitle: 'BBC 6 Minute English',
        startMs: 1000,
        endMs: 4000,
        word: '',
        en: 'Consistency beats intensity.',
        zh: '坚持胜过爆发。',
        note: '',
        createdAt: now,
      ),
      Favorite(
        id: 2,
        kind: kFavoriteKindWord,
        mediaId: 10,
        mediaTitle: 'BBC 6 Minute English',
        startMs: 5000,
        endMs: 9000,
        word: 'resilient',
        en: 'Children are remarkably resilient.',
        zh: '孩子们有着惊人的适应力。',
        note: 'adj. 有韧性的',
        createdAt: now,
      ),
      Favorite(
        id: 3,
        kind: kFavoriteKindWord,
        mediaId: null,
        mediaTitle: 'Deleted Talk',
        startMs: 2000,
        endMs: 6000,
        word: 'nuance',
        en: 'Notice the subtle nuance.',
        zh: '注意细微差别。',
        note: 'n. 细微差别',
        createdAt: now,
      ),
    ];

    test('按难句/生词分类并支持按单词、英文、中文、备注、来源标题搜索', () {
      expect(
        filterFavorites(items, kind: kFavoriteKindSentence).map((e) => e.id),
        [1],
      );
      expect(filterFavorites(items, kind: kFavoriteKindWord).map((e) => e.id), [
        2,
        3,
      ]);
      expect(
        filterFavorites(
          items,
          kind: kFavoriteKindWord,
          query: 'RESILIENT',
        ).map((e) => e.id),
        [2],
      );
      expect(
        filterFavorites(
          items,
          kind: kFavoriteKindWord,
          query: '细微差别',
        ).map((e) => e.id),
        [3],
      );
      expect(
        filterFavorites(
          items,
          kind: kFavoriteKindSentence,
          query: '坚持',
        ).map((e) => e.id),
        [1],
      );
    });
  });
}
