import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/database/app_database.dart';
import '../../core/subtitle/subtitle.dart';

/// 一篇内置分级英语听力素材的元数据。
class BuiltinMaterial {
  const BuiltinMaterial({
    required this.id,
    required this.level,
    required this.title,
    required this.summary,
    required this.audioAsset,
    required this.subtitleAsset,
    required this.durationSec,
    required this.cueCount,
  });

  final String id;
  final String level;
  final String title;
  final String summary;
  final String audioAsset;
  final String subtitleAsset;
  final int durationSec;
  final int cueCount;

  /// 用于在 [MediaItem.audioRelPath] 中唯一标识内置素材的前缀。
  String get pathMarker => 'builtin_${id}_';
}

/// 6 篇 100% 原创的 CEFR A1–C2 分级双语内置素材。
const List<BuiltinMaterial> kBuiltinMaterials = [
  BuiltinMaterial(
    id: 'a1_coffee_shop',
    level: 'A1',
    title: 'A1 · 咖啡店点单',
    summary: '简单礼貌的点餐对话，涵盖饮品选择、加购点心与结账。',
    audioAsset: 'assets/builtin/a1_coffee_shop.mp3',
    subtitleAsset: 'assets/builtin/a1_coffee_shop.srt',
    durationSec: 27,
    cueCount: 7,
  ),
  BuiltinMaterial(
    id: 'a2_weekend_trip',
    level: 'A2',
    title: 'A2 · 更改周末行程',
    summary: '根据天气预报与朋友协商改期出发时间与集合地点。',
    audioAsset: 'assets/builtin/a2_weekend_trip.mp3',
    subtitleAsset: 'assets/builtin/a2_weekend_trip.srt',
    durationSec: 27,
    cueCount: 7,
  ),
  BuiltinMaterial(
    id: 'b1_remote_work',
    level: 'B1',
    title: 'B1 · 居家办公与专注',
    summary: '讨论远程工作时如何建立开工与收工习惯，守住生活边界。',
    audioAsset: 'assets/builtin/b1_remote_work.mp3',
    subtitleAsset: 'assets/builtin/b1_remote_work.srt',
    durationSec: 33,
    cueCount: 7,
  ),
  BuiltinMaterial(
    id: 'b2_team_feedback',
    level: 'B2',
    title: 'B2 · 有效的团队反馈',
    summary: '阐述建设性反馈为何聚焦具体行为，以及它如何增强团队信任。',
    audioAsset: 'assets/builtin/b2_team_feedback.mp3',
    subtitleAsset: 'assets/builtin/b2_team_feedback.srt',
    durationSec: 34,
    cueCount: 7,
  ),
  BuiltinMaterial(
    id: 'c1_city_library',
    level: 'C1',
    title: 'C1 · 社区空间的改造',
    summary: '讨论公共图书馆如何从借阅档案馆转型为多功能社区中心。',
    audioAsset: 'assets/builtin/c1_city_library.mp3',
    subtitleAsset: 'assets/builtin/c1_city_library.srt',
    durationSec: 43,
    cueCount: 7,
  ),
  BuiltinMaterial(
    id: 'c2_digital_attention',
    level: 'C2',
    title: 'C2 · 数字时代的注意力',
    summary: '高级议论文体，探讨信息过载环境下如何保持专注与理性自主。',
    audioAsset: 'assets/builtin/c2_digital_attention.mp3',
    subtitleAsset: 'assets/builtin/c2_digital_attention.srt',
    durationSec: 43,
    cueCount: 7,
  ),
];

/// 将内置分级素材写入 App 本地目录与 SQLite 数据库。
class BuiltinMaterialsService {
  BuiltinMaterialsService({
    required this.db,
    required this.docsDir,
    AssetBundle? bundle,
  }) : bundle = bundle ?? rootBundle;

  final AppDatabase db;
  final Directory docsDir;
  final AssetBundle bundle;

  /// 通过 `audioRelPath` 前缀判断内置素材是否已加入资料库，避免受用户重命名或同名导入影响。
  bool isInstalled(BuiltinMaterial item, List<MediaItem> existing) {
    final marker = item.pathMarker;
    return existing.any((m) => m.audioRelPath.contains(marker));
  }

  /// 安装单篇内置素材，返回新生成的资料 id；失败时清理临时目录并向上抛出异常。
  Future<int> install(BuiltinMaterial item) async {
    final folder =
        'media/${item.pathMarker}${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(docsDir.path, folder));
    await dir.create(recursive: true);

    try {
      final audioBytes = await bundle.load(item.audioAsset);
      final rawSubtitle = await bundle.loadString(item.subtitleAsset);
      final cues = splitBilingual(parseSubtitle(rawSubtitle));
      if (cues.isEmpty) {
        throw StateError('内置字幕为空或格式无效：${item.subtitleAsset}');
      }

      const fileName = 'audio.mp3';
      final audioFile = File(p.join(dir.path, fileName));
      await audioFile.writeAsBytes(
        audioBytes.buffer.asUint8List(
          audioBytes.offsetInBytes,
          audioBytes.lengthInBytes,
        ),
        flush: true,
      );

      return await db.insertMediaWithLines(
        title: item.title,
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
    } catch (_) {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  }

  /// 依次添加尚未安装的内置素材，返回本次新增数量。
  Future<int> installAll(List<MediaItem> existing) async {
    var added = 0;
    for (final item in kBuiltinMaterials) {
      if (isInstalled(item, existing)) continue;
      await install(item);
      added++;
    }
    return added;
  }
}
