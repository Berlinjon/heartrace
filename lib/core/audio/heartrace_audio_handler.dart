import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import 'audio_engine.dart';
import 'audio_models.dart';

/// 结合 `audio_service`、`just_audio` 与 `audio_session` 的音频处理器：
/// 负责后台播放、Android 通知栏与 Pixel 锁屏媒体控制、iOS 锁屏控制中心以及音频焦点中断处理。
class HearTraceAudioHandler extends BaseAudioHandler
    with SeekHandler
    implements AudioEngine {
  HearTraceAudioHandler({AudioPlayer? player})
    : _player = player ?? AudioPlayer() {
    _bindPlayerStreams();
    unawaited(_configureAudioSession());
  }

  final AudioPlayer _player;
  final _snapshotController = StreamController<AudioEngineSnapshot>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();

  AudioEngineSnapshot _snapshot = const AudioEngineSnapshot();
  PlaybackTrack? _currentTrack;
  bool _resumeAfterInterruption = false;
  bool _disposed = false;

  late final StreamSubscription<PlaybackEvent> _eventSub;
  late final StreamSubscription<PlayerState> _playerStateSub;
  late final StreamSubscription<Duration?> _durationSub;
  late final StreamSubscription<double> _speedSub;
  late final StreamSubscription<Duration> _positionSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;

  /// 初始化 `audio_service` 并返回可用的 [HearTraceAudioHandler]。
  static Future<HearTraceAudioHandler> init() {
    return AudioService.init(
      builder: () => HearTraceAudioHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.berlinjon.heartrace.channel.audio',
        androidNotificationChannelName: '听迹音频播放',
        androidNotificationChannelDescription: '英语精听音频后台播放与锁屏控制',
        androidNotificationOngoing: false,
        // Android 12+ 后台重新拉起前台服务会触发 ForegroundServiceStartNotAllowedException，
        // 暂停时保持前台服务可避免锁屏恢复播放崩溃。
        androidStopForegroundOnPause: false,
        fastForwardInterval: kSeekStep,
        rewindInterval: kSeekStep,
      ),
    );
  }

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      _noisySub = session.becomingNoisyEventStream.listen((_) {
        if (_player.playing) {
          unawaited(pause());
        }
      });
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              unawaited(_player.setVolume(0.35));
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              if (_player.playing) {
                _resumeAfterInterruption = true;
                unawaited(pause());
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              unawaited(_player.setVolume(1.0));
            case AudioInterruptionType.pause:
              if (_resumeAfterInterruption) {
                _resumeAfterInterruption = false;
                unawaited(play());
              }
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = false;
          }
        }
      });
    } catch (_) {
      // 在无原生平台通道的环境（如测试）中安全忽略。
    }
  }

  void _bindPlayerStreams() {
    _eventSub = _player.playbackEventStream.listen(
      (_) => _syncState(),
      onError: (Object error, StackTrace _) {
        _emitSnapshot(
          _snapshot.copyWith(
            status: PlaybackStatus.error,
            playing: false,
            errorMessage: error.toString(),
          ),
        );
      },
    );
    _playerStateSub = _player.playerStateStream.listen((_) => _syncState());
    _durationSub = _player.durationStream.listen((duration) {
      _updateMediaItemDuration(duration);
      _syncState();
    });
    _speedSub = _player.speedStream.listen((_) => _syncState());

    // 50~100ms 间隔的稳定进度流，满足 M3 字幕高亮同步与 M4 片段循环检测精度。
    _positionSub = _player
        .createPositionStream(
          steps: 2000,
          minPeriod: const Duration(milliseconds: 50),
          maxPeriod: const Duration(milliseconds: 100),
        )
        .listen((pos) {
          if (_disposed) return;
          if (!_positionController.isClosed) {
            _positionController.add(pos);
          }
          _snapshot = _snapshot.copyWith(position: pos);
        });
  }

  void _updateMediaItemDuration(Duration? duration) {
    final track = _currentTrack;
    if (track == null) return;
    mediaItem.add(
      MediaItem(
        id: track.mediaId.toString(),
        title: track.title,
        album: '听迹',
        duration: duration,
      ),
    );
  }

  void _syncState() {
    if (_disposed) return;
    final processing = _player.processingState;
    final isCompleted = processing == ProcessingState.completed;
    final isPlaying = _player.playing && !isCompleted;
    final position = _player.position;
    final duration = _player.duration ?? Duration.zero;
    final speed = clampPlaybackSpeed(_player.speed);

    final status = switch (processing) {
      ProcessingState.idle => PlaybackStatus.idle,
      ProcessingState.loading ||
      ProcessingState.buffering => PlaybackStatus.loading,
      ProcessingState.ready => PlaybackStatus.ready,
      ProcessingState.completed => PlaybackStatus.completed,
    };

    _emitSnapshot(
      AudioEngineSnapshot(
        status: status,
        playing: isPlaying,
        position: position,
        duration: duration,
        speed: speed,
      ),
    );

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.rewind,
          if (isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.setSpeed,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (processing) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: isPlaying,
        updatePosition: position,
        bufferedPosition: _player.bufferedPosition,
        speed: speed,
      ),
    );
  }

  void _emitSnapshot(AudioEngineSnapshot next) {
    _snapshot = next;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(next);
    }
  }

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<AudioEngineSnapshot> get snapshotStream => _snapshotController.stream;

  @override
  AudioEngineSnapshot get currentSnapshot => _snapshot;

  @override
  Future<Duration?> loadFile(
    PlaybackTrack track, {
    Duration initialPosition = Duration.zero,
  }) async {
    _currentTrack = track;
    _emitSnapshot(
      _snapshot.copyWith(
        status: PlaybackStatus.loading,
        playing: false,
        position: initialPosition,
        clearError: true,
      ),
    );
    mediaItem.add(
      MediaItem(id: track.mediaId.toString(), title: track.title, album: '听迹'),
    );
    try {
      final duration = await _player.setAudioSource(
        AudioSource.file(track.filePath),
        initialPosition: initialPosition,
      );
      _updateMediaItemDuration(duration);
      _syncState();
      return duration;
    } catch (e) {
      _emitSnapshot(
        _snapshot.copyWith(
          status: PlaybackStatus.error,
          playing: false,
          errorMessage: '无法加载音频：$e',
        ),
      );
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    _currentTrack = null;
    await _player.stop();
    await super.stop();
    _emitSnapshot(
      AudioEngineSnapshot(status: PlaybackStatus.idle, speed: _snapshot.speed),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    final duration = _player.duration;
    var target = position.isNegative ? Duration.zero : position;
    if (duration != null && target > duration) {
      target = duration;
    }
    await _player.seek(target);
    if (!_positionController.isClosed) {
      _positionController.add(target);
    }
    _syncState();
  }

  @override
  Future<void> setSpeed(double speed) async {
    final clamped = clampPlaybackSpeed(speed);
    await _player.setSpeed(clamped);
    _syncState();
  }

  @override
  Future<void> rewind() => seek(_player.position - kSeekStep);

  @override
  Future<void> fastForward() => seek(_player.position + kSeekStep);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _eventSub.cancel();
    await _playerStateSub.cancel();
    await _durationSub.cancel();
    await _speedSub.cancel();
    await _positionSub.cancel();
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    await _player.dispose();
    await _snapshotController.close();
    await _positionController.close();
  }
}
