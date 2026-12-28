import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import '../../core/database/app_database.dart';
import '../../core/subtitle/subtitle.dart';

/// 导入流程的用户可读异常（用于直接展示友好提示）。
class ImportException implements Exception {
  const ImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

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
    await _validateAudioFile(audio);

    final cues = await _loadCues(
      bilingualSubtitle,
      englishSubtitle,
      chineseSubtitle,
    );

    final folder = 'media/${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(docsDir.path, folder));
    await dir.create(recursive: true);
    final ext = p.extension(audio.path).toLowerCase();
    final fileName = 'audio${ext.isEmpty ? '.bin' : ext}';

    try {
      await audio.copy(p.join(dir.path, fileName));
      return await db.insertMediaWithLines(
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
    } on ImportException {
      await _cleanupDir(dir);
      rethrow;
    } catch (_) {
      await _cleanupDir(dir);
      throw const ImportException('音频保存失败，请确认设备存储空间充足且文件可读');
    }
  }

  Future<void> _validateAudioFile(File audio) async {
    if (!await audio.exists()) {
      throw const ImportException('找不到所选音频文件，请重新选择');
    }
    int size;
    try {
      size = await audio.length();
    } catch (_) {
      throw const ImportException('无法读取所选音频文件，请检查文件权限或重新选择');
    }
    if (size <= 0) {
      throw const ImportException('所选音频文件为空或已损坏，请重新选择');
    }
  }

  Future<List<BilingualCue>> _loadCues(File? both, File? en, File? zh) async {
    if (both != null) {
      final parsed = await _parseSubtitleFile(both, label: '字幕文件');
      return splitBilingual(parsed);
    }
    if (en != null && zh != null) {
      final parsedEn = await _parseSubtitleFile(en, label: '英文字幕文件');
      final parsedZh = await _parseSubtitleFile(zh, label: '中文字幕文件');
      return mergeBilingual(parsedEn, parsedZh);
    }
    if (en != null) {
      final parsed = await _parseSubtitleFile(en, label: '英文字幕文件');
      return splitBilingual(parsed);
    }
    if (zh != null) {
      final parsed = await _parseSubtitleFile(zh, label: '中文字幕文件');
      return splitBilingual(parsed);
    }
    return const [];
  }

  Future<List<SubtitleCue>> _parseSubtitleFile(
    File file, {
    required String label,
  }) async {
    if (!await file.exists()) {
      throw ImportException('找不到所选$label，请重新选择');
    }
    String raw;
    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw ImportException('$label内容为空，请确认文件是否完整');
      }
      raw = utf8.decode(bytes, allowMalformed: true);
    } on ImportException {
      rethrow;
    } catch (_) {
      throw ImportException('无法读取$label，请检查文件权限后重试');
    }

    final parsed = parseSubtitle(raw);
    if (parsed.isEmpty) {
      throw ImportException('$label为空或格式无法识别，请确认是有效的 SRT / VTT / LRC 字幕');
    }
    return parsed;
  }

  Future<void> _cleanupDir(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // 清理失败不再掩盖原始异常。
    }
  }

  /// 删除资料：数据库记录（字幕随之级联删除）和复制的音频文件。
  Future<void> remove(MediaItem item) async {
    await db.deleteMedia(item.id);
    final file = File(p.join(docsDir.path, item.audioRelPath));
    if (await file.parent.exists()) {
      await file.parent.delete(recursive: true);
    }
  }
}
