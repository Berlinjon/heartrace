import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'import_service.dart';

/// 从系统「用其他应用打开 / 分享」收到的待导入文件组合。
class IncomingImportPayload {
  const IncomingImportPayload({this.audio, this.subtitle});

  final File? audio;
  final File? subtitle;

  bool get isEmpty => audio == null && subtitle == null;
}

/// 将外部传入的本地文件路径按扩展名归类为音频与字幕（取首个匹配的音频与字幕）。
IncomingImportPayload classifyIncomingFiles(List<String> paths) {
  File? audio;
  File? subtitle;
  for (final raw in paths) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final rawExt = p.extension(trimmed).toLowerCase();
    final ext = rawExt.startsWith('.') ? rawExt.substring(1) : rawExt;
    if (audio == null && ImportService.audioExtensions.contains(ext)) {
      audio = File(trimmed);
    } else if (subtitle == null &&
        ImportService.subtitleExtensions.contains(ext)) {
      subtitle = File(trimmed);
    }
  }
  return IncomingImportPayload(audio: audio, subtitle: subtitle);
}

/// 与原生端（Android Intent / iOS Open-In）通信的轻量级 MethodChannel 封装。
class IncomingMediaChannel {
  static const MethodChannel _channel = MethodChannel(
    'com.berlinjon.heartrace/incoming_media',
  );

  /// 获取冷启动时携带的待导入文件路径列表；不支持或无数据时返回空列表。
  static Future<List<String>> fetchInitialFiles() async {
    try {
      final result = await _channel.invokeListMethod<String>(
        'getInitialIncomingFiles',
      );
      return result ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// 注册热启动期间收到系统分享文件的回调。
  static void setIncomingHandler(void Function(List<String> paths)? onFiles) {
    if (onFiles == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingFiles') {
        final raw = call.arguments;
        if (raw is List) {
          final paths = raw.whereType<String>().toList(growable: false);
          if (paths.isNotEmpty) {
            onFiles(paths);
          }
        }
      }
    });
  }
}
