import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import '../../core/database/app_database.dart';
import '../../core/subtitle/subtitle.dart';

/// 把用户选择的本地音频（和可选字幕）导入 App：
/// 复制到 App 自己的文件夹，解析字幕，写入数据库。
class ImportService {
  ImportService({required this.db, required this.docsDir});

  final AppDatabase db;

  /// App 文档目录；音频会复制到 `<docsDir>/media/<时间戳>/`。
  final Directory docsDir;

  static const audioExtensions = [
    'mp3',
    'm4a',
    'aac',
    'wav',
    'flac',
    'ogg',
    'opus',
  ];
  static const subtitleExtensions = ['srt', 'vtt', 'lrc'];

  /// [bilingualSubtitle]：单文件双语字幕；
  /// [englishSubtitle]/[chineseSubtitle]：英、中各一个文件。
  /// 三者都可不传（只导入音频）。优先使用 [bilingualSubtitle]。
  Future<int> import({
    required File audio,
    String? title,
    File? bilingualSubtitle,
    File? englishSubtitle,
    File? chineseSubtitle,
  }) async {
    final cues = await _loadCues(
      bilingualSubtitle,
      englishSubtitle,
      chineseSubtitle,
    );

    final folder = 'media/${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(docsDir.path, folder));
    await dir.create(recursive: true);
    final fileName = 'audio${p.extension(audio.path).toLowerCase()}';
    await audio.copy(p.join(dir.path, fileName));

    return db.insertMediaWithLines(
      title: (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : p.basenameWithoutExtension(audio.path),
      audioRelPath: '$folder/$fileName',
      lines: (mediaId) => [
        for (var i = 0; i < cues.length; i++)
          SubtitleLinesCompanion.insert(
            mediaId: mediaId,
            idx: i,
            startMs: cues[i].startMs,
            endMs: cues[i].endMs,
            en: Value(cues[i].en),
            zh: Value(cues[i].zh),
          ),
      ],
    );
  }

  Future<List<BilingualCue>> _loadCues(File? both, File? en, File? zh) async {
    if (both != null) return splitBilingual(parseSubtitle(await _read(both)));
    if (en != null && zh != null) {
      return mergeBilingual(
        parseSubtitle(await _read(en)),
        parseSubtitle(await _read(zh)),
      );
    }
    if (en != null) return splitBilingual(parseSubtitle(await _read(en)));
    if (zh != null) return splitBilingual(parseSubtitle(await _read(zh)));
    return const [];
  }

  Future<String> _read(File f) async =>
      utf8.decode(await f.readAsBytes(), allowMalformed: true);

  /// 删除资料：数据库记录（字幕随之级联删除）和复制的音频文件。
  Future<void> remove(MediaItem item) async {
    await db.deleteMedia(item.id);
    final file = File(p.join(docsDir.path, item.audioRelPath));
    if (await file.parent.exists()) {
      await file.parent.delete(recursive: true);
    }
  }
}
