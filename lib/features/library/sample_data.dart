import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/database/app_database.dart';
import '../../core/subtitle/subtitle.dart';

/// 新手入门示例资料标题。
const String kSampleMaterialTitle = '示例：听迹 · HearTrace 英语精听入门';

/// 内置示例音频资源路径（约 40.65 秒 / 40647 ms 的原创英文慢速朗读）。
const String kSampleAudioAsset = 'assets/sample/sample_en.mp3';

/// 内置示例双语字幕资源路径（与音频毫秒级对齐的 8 句中英字幕）。
const String kSampleSubtitleAsset = 'assets/sample/sample_bilingual.srt';

/// 写入本地后的示例音频文件名。
const String kSampleAudioFileName = 'audio.mp3';

/// 内置示例音频时长（毫秒）。
const int kSampleDurationMs = 40647;

/// 与 [kSampleSubtitleAsset] 对齐的 8 句双语示例字幕，涵盖盲听、点句跳转、单句循环、慢速与收藏引导。
const List<BilingualCue> kSampleBilingualCues = [
  BilingualCue(
    startMs: 290,
    endMs: 5570,
    en: 'Welcome to HearTrace, a quiet space for practicing your English.',
    zh: '欢迎来到听迹。这里很安静，适合练习英语。',
  ),
  BilingualCue(
    startMs: 5980,
    endMs: 9910,
    en: 'Put on your headphones and listen to this short passage once.',
    zh: '戴上耳机，先把这篇短文听一遍。',
  ),
  BilingualCue(
    startMs: 10210,
    endMs: 14710,
    en: 'Try to understand the main idea before reading the subtitles.',
    zh: '先试着听懂大意，再看字幕。',
  ),
  BilingualCue(
    startMs: 14960,
    endMs: 19940,
    en: 'Then read along and play each sentence again, one at a time.',
    zh: '然后对照字幕，逐句重听。',
  ),
  BilingualCue(
    startMs: 20350,
    endMs: 25200,
    en: 'If something is hard to hear, slow down the audio a little.',
    zh: '如果有些内容听不清，就把播放速度调慢一点。',
  ),
  BilingualCue(
    startMs: 25530,
    endMs: 30070,
    en: 'Save any difficult sentences so you can review them later.',
    zh: '收藏难句，方便以后回来复习。',
  ),
  BilingualCue(
    startMs: 30460,
    endMs: 35230,
    en: 'You can also add your own audio and learn at your own pace.',
    zh: '你也可以导入自己的音频，按照自己的节奏学习。',
  ),
  BilingualCue(
    startMs: 35610,
    endMs: 40010,
    en: 'With a little practice each day, listening will get easier.',
    zh: '每天练习一点点，听英语就会变得越来越轻松。',
  ),
];

/// 一键写入内置示例资料到本地目录与数据库，供新用户快速体验全部精听功能。
class SampleDataService {
  SampleDataService({
    required this.db,
    required this.docsDir,
    AssetBundle? bundle,
  }) : bundle = bundle ?? rootBundle;

  final AppDatabase db;
  final Directory docsDir;
  final AssetBundle bundle;

  Future<int> installSampleMaterial() async {
    final folder = 'media/sample_${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(docsDir.path, folder));
    await dir.create(recursive: true);

    try {
      final audioFile = File(p.join(dir.path, kSampleAudioFileName));
      final audioBytes = await bundle.load(kSampleAudioAsset);
      await audioFile.writeAsBytes(
        audioBytes.buffer.asUint8List(
          audioBytes.offsetInBytes,
          audioBytes.lengthInBytes,
        ),
        flush: true,
      );

      final cues = await _loadSampleCues();
      return await db.insertMediaWithLines(
        title: kSampleMaterialTitle,
        audioRelPath: '$folder/$kSampleAudioFileName',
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
    } catch (_) {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<List<BilingualCue>> _loadSampleCues() async {
    try {
      final raw = await bundle.loadString(kSampleSubtitleAsset);
      final parsed = splitBilingual(parseSubtitle(raw));
      if (parsed.length == kSampleBilingualCues.length) {
        return parsed;
      }
    } catch (_) {
      // 资源读取失败时回退到内置常量，保证示例资料仍可加载。
    }
    return kSampleBilingualCues;
  }
}
