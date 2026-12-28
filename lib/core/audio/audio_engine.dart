import 'audio_models.dart';

/// 音频播放引擎抽象接口，屏蔽底层 just_audio / audio_service 细节，便于单元测试与后续扩展。
abstract class AudioEngine {
  /// 高频实时播放进度流（供 M3 字幕同步高亮与 M4 片段循环边界检测使用）。
  Stream<Duration> get positionStream;

  /// 播放器核心状态快照流（播放/暂停、加载中、总时长、倍速、错误等）。
  Stream<AudioEngineSnapshot> get snapshotStream;

  /// 当前最新状态快照。
  AudioEngineSnapshot get currentSnapshot;

  /// 加载本地音频文件，并可选定位到 [initialPosition]。返回解析出的音频总时长。
  Future<Duration?> loadFile(
    PlaybackTrack track, {
    Duration initialPosition = Duration.zero,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  Future<void> seek(Duration position);

  Future<void> setSpeed(double speed);

  Future<void> dispose();
}

/// 空实现引擎：不触发原生平台通道，作为 Provider 安全默认值供无音频依赖的 Widget 测试使用。
class NoopAudioEngine implements AudioEngine {
  const NoopAudioEngine();

  @override
  Stream<Duration> get positionStream => const Stream.empty();

  @override
  Stream<AudioEngineSnapshot> get snapshotStream => const Stream.empty();

  @override
  AudioEngineSnapshot get currentSnapshot => const AudioEngineSnapshot();

  @override
  Future<Duration?> loadFile(
    PlaybackTrack track, {
    Duration initialPosition = Duration.zero,
  }) async => Duration.zero;

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {}
}
