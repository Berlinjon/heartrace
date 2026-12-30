import 'dart:io';

import 'pronunciation_models.dart';

/// 默认英语评估语种。
const String kDefaultPronunciationLocale = 'en-US';

/// 发音评估服务抽象接口。
///
/// UI 层与复习调度层仅依赖本接口；后续可扩展 Azure Speech（BYOK）、
/// 官方后端代理或端侧离线模型而无需改动上层调用。
abstract class PronunciationScorer {
  /// 评估实现标识（例如 `azure_speech`）。
  String get providerId;

  /// 当前是否已完成必要配置（例如 Key / Region）。
  bool get isConfigured;

  /// 对单句跟读音频文件（16kHz 单声道 PCM WAV）进行发音评估。
  ///
  /// [referenceText] 为目标字幕英文原文；[locale] 默认 `en-US`。
  /// 失败时抛出 [PronunciationException]。
  Future<PronunciationResult> assess({
    required File wavFile,
    required String referenceText,
    String locale = kDefaultPronunciationLocale,
  });

  /// 释放底层资源（如 HTTP 客户端）。
  void dispose() {}
}
