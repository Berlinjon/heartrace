import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Azure Speech 等短音频评估推荐的采样率（Hz）。
const int kRecordingSampleRate = 16000;

/// 单声道录制，避免双声道体积翻倍并符合评估接口要求。
const int kRecordingChannels = 1;

/// 有效跟读最短时长阈值（毫秒），过短易误触或触发异常高分。
const int kMinRecordingDurationMs = 600;

/// 跟读录音文件信息。
class VoiceRecordingClip {
  const VoiceRecordingClip({
    required this.filePath,
    required this.duration,
  });

  final String filePath;
  final Duration duration;

  bool get isTooShort => duration.inMilliseconds < kMinRecordingDurationMs;
}

/// 跟读录音服务抽象接口，便于单元测试替换。
abstract class VoiceRecorderService {
  /// 检查并请求麦克风权限。
  Future<bool> hasPermission();

  /// 当前是否正在录音。
  Future<bool> isRecording();

  /// 开始录制 16kHz 单声道 PCM WAV 音频，返回目标文件路径。
  Future<String> start({String? fileNamePrefix});

  /// 停止录音并返回录音片段元数据；若未在录音则返回 `null`。
  Future<VoiceRecordingClip?> stop();

  /// 取消当前录音并尝试删除临时文件。
  Future<void> cancel();

  /// 删除指定临时录音文件（忽略不存在错误）。
  Future<void> deleteClip(String filePath);

  /// 释放底层录音机资源。
  Future<void> dispose();
}

/// 基于 `record` 包（BSD-3-Clause）的本地跟读录音实现。
class RecordVoiceRecorderService implements VoiceRecorderService {
  RecordVoiceRecorderService({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  DateTime? _startedAt;
  String? _currentPath;

  static const RecordConfig _wavConfig = RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: kRecordingSampleRate,
    numChannels: kRecordingChannels,
    echoCancel: true,
    noiseSuppress: true,
  );

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<bool> isRecording() => _recorder.isRecording();

  @override
  Future<String> start({String? fileNamePrefix}) async {
    final tempDir = await getTemporaryDirectory();
    final recordDir = Directory(p.join(tempDir.path, 'heartrace_shadowing'));
    if (!recordDir.existsSync()) {
      await recordDir.create(recursive: true);
    }

    final prefix = (fileNamePrefix ?? 'shadow').replaceAll(
      RegExp(r'[^a-zA-Z0-9_-]'),
      '_',
    );
    final fileName = '${prefix}_${DateTime.now().millisecondsSinceEpoch}.wav';
    final path = p.join(recordDir.path, fileName);

    _currentPath = path;
    _startedAt = DateTime.now();
    await _recorder.start(_wavConfig, path: path);
    return path;
  }

  @override
  Future<VoiceRecordingClip?> stop() async {
    final startedAt = _startedAt;
    final recordedPath = await _recorder.stop() ?? _currentPath;
    _startedAt = null;
    _currentPath = null;

    if (recordedPath == null || recordedPath.isEmpty) return null;
    final duration = startedAt == null
        ? Duration.zero
        : DateTime.now().difference(startedAt);
    return VoiceRecordingClip(filePath: recordedPath, duration: duration);
  }

  @override
  Future<void> cancel() async {
    final path = _currentPath;
    _startedAt = null;
    _currentPath = null;
    await _recorder.cancel();
    if (path != null) {
      await deleteClip(path);
    }
  }

  @override
  Future<void> deleteClip(String filePath) async {
    final file = File(filePath);
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {
        // 忽略临时文件删除失败，避免影响主流程。
      }
    }
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}
