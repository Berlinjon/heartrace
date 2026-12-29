import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/features/library/import_service.dart';

void main() {
  late AppDatabase db;
  late Directory tmp;
  late ImportService service;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    tmp = await Directory.systemTemp.createTemp('heartrace_test');
    service = ImportService(
      db: db,
      docsDir: Directory(p.join(tmp.path, 'docs')),
    );
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<File> write(String name, String content) async {
    final f = File(p.join(tmp.path, name));
    await f.writeAsString(content);
    return f;
  }

  test('导入音频 + 英文/中文两个字幕文件', () async {
    final audio = await write('lesson1.mp3', 'fake-audio');
    final en = await write(
      'en.srt',
      '1\n00:00:01,000 --> 00:00:03,000\nHello.\n',
    );
    final zh = await write('zh.srt', '1\n00:00:01,000 --> 00:00:03,000\n你好。\n');

    final id = await service.import(
      audio: audio,
      englishSubtitle: en,
      chineseSubtitle: zh,
    );

    final item = (await db.findMedia(id))!;
    expect(item.title, 'lesson1');
    expect(item.cueCount, 1);
    expect(
      File(p.join(tmp.path, 'docs', item.audioRelPath)).existsSync(),
      isTrue,
    );
    final lines = await db.linesFor(id);
    expect(lines.single.en, 'Hello.');
    expect(lines.single.zh, '你好。');
  });

  test('只导入音频，没有字幕', () async {
    final audio = await write('talk.m4a', 'x');
    final id = await service.import(audio: audio, title: '  我的播客 ');
    expect((await db.findMedia(id))!.title, '我的播客');
    expect(await db.linesFor(id), isEmpty);
  });

  test('删除资料会同时删除字幕和音频文件', () async {
    final audio = await write('a.mp3', 'x');
    final sub = await write(
      'b.srt',
      '1\n00:00:01,000 --> 00:00:02,000\nHi.\nHey 你好\n',
    );
    final id = await service.import(audio: audio, bilingualSubtitle: sub);
    final item = (await db.findMedia(id))!;

    await service.remove(item);

    expect(await db.findMedia(id), isNull);
    expect(await db.linesFor(id), isEmpty);
    expect(
      File(p.join(tmp.path, 'docs', item.audioRelPath)).existsSync(),
      isFalse,
    );
  });
}
