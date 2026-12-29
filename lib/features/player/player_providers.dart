import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/playback_storage.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../library/library_providers.dart';
import 'player_controller.dart';
import 'player_state.dart';

/// 底层音频引擎 Provider。
/// 真实运行时在 `main.dart` 中通过 `AudioService.init` 注入 `HearTraceAudioHandler`；
/// 测试中可按需覆写为 `FakeAudioEngine`，默认使用不依赖平台通道的 `NoopAudioEngine`。
final audioEngineProvider = Provider<AudioEngine>(
  (ref) => const NoopAudioEngine(),
);

/// 播放进度与倍速持久化 Provider。
/// 真实运行时在 `main.dart` 中覆写为 `SharedPreferencesPlaybackStorage`。
final playbackStorageProvider = Provider<PlaybackStorage>(
  (ref) => InMemoryPlaybackStorage(),
);

/// 播放器主状态控制器 Provider。
final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerState>(PlayerController.new);

/// 稳定的实时播放进度流 Provider（供 M3 字幕同步高亮直接 watch）。
final playbackPositionStreamProvider = StreamProvider<Duration>(
  (ref) => ref.watch(playerControllerProvider.notifier).positionStream,
);

/// 读取指定音频对应的双语字幕列表（按 idx 升序），供播放页与后续精听功能共用。
final mediaSubtitlesProvider = FutureProvider.family<List<TimedSubtitle>, int>((
  ref,
  mediaId,
) async {
  final rows = await ref.watch(databaseProvider).linesFor(mediaId);
  return [
    for (final row in rows)
      TimedSubtitle(
        idx: row.idx,
        startMs: row.startMs,
        endMs: row.endMs,
        en: row.en,
        zh: row.zh,
      ),
  ];
});
