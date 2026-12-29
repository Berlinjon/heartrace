import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  late FakeAudioEngine engine;
  late InMemoryPlaybackStorage storage;
  late ProviderContainer container;

  const track1 = PlaybackTrack(
    mediaId: 1,
    title: 'Lesson 1',
    filePath: '/tmp/lesson1.mp3',
    cueCount: 12,
  );
  const track2 = PlaybackTrack(
    mediaId: 2,
    title: 'Lesson 2',
    filePath: '/tmp/lesson2.mp3',
    cueCount: 5,
  );

  setUp(() {
    engine = FakeAudioEngine(trackDuration: const Duration(seconds: 120));
    storage = InMemoryPlaybackStorage();
    container = ProviderContainer(
      overrides: [
        audioEngineProvider.overrideWithValue(engine),
        playbackStorageProvider.overrideWithValue(storage),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await engine.dispose();
  });

  test('加载音频自动恢复上次进度与倍速，并支持播放/暂停/拖动/快进快退', () async {
    await storage.savePosition(1, const Duration(seconds: 35));
    await storage.saveSpeed(1.25);

    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1);

    var state = container.read(playerControllerProvider);
    expect(state.currentTrack, track1);
    expect(state.playing, isTrue);
    expect(state.position, const Duration(seconds: 35));
    expect(state.duration, const Duration(seconds: 120));
    expect(state.speed, 1.25);
    expect(engine.lastInitialPosition, const Duration(seconds: 35));

    await ctl.pause();
    state = container.read(playerControllerProvider);
    expect(state.playing, isFalse);

    await ctl.seek(const Duration(seconds: 50));
    expect(await storage.loadPosition(1), const Duration(seconds: 50));

    await ctl.skipForward();
    expect(
      container.read(playerControllerProvider).position,
      const Duration(seconds: 55),
    );

    await ctl.skipBackward();
    expect(
      container.read(playerControllerProvider).position,
      const Duration(seconds: 50),
    );
  });

  test('若上次进度已接近结尾则从头开始播放，播完后进度归零', () async {
    await storage.savePosition(
      1,
      const Duration(seconds: 119, milliseconds: 500),
    );

    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1);
    expect(container.read(playerControllerProvider).position, Duration.zero);

    await ctl.seek(const Duration(seconds: 40));
    expect(await storage.loadPosition(1), const Duration(seconds: 40));

    engine.emitCompleted();
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(playerControllerProvider).status,
      PlaybackStatus.completed,
    );
    expect(await storage.loadPosition(1), Duration.zero);
  });

  test('切歌前保存上一条音频进度，且实时进度流在切歌期间保持稳定不断开', () async {
    final ctl = container.read(playerControllerProvider.notifier);
    final emitted = <Duration>[];
    final sub = ctl.positionStream.listen(emitted.add);

    await ctl.openTrack(track1);
    engine.emitPosition(const Duration(seconds: 18));
    await Future<void>.delayed(Duration.zero);

    await ctl.openTrack(track2);
    expect(await storage.loadPosition(1), const Duration(seconds: 18));

    engine.emitPosition(const Duration(seconds: 6));
    await Future<void>.delayed(Duration.zero);

    expect(emitted, contains(const Duration(seconds: 18)));
    expect(emitted, contains(const Duration(seconds: 6)));
    await sub.cancel();
  });

  test('调节倍速在 0.5–2.0 之间并持久化', () async {
    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1, autoPlay: false);

    await ctl.setSpeed(1.75);
    expect(container.read(playerControllerProvider).speed, 1.75);
    expect(await storage.loadSpeed(), 1.75);

    await ctl.setSpeed(0.2);
    expect(container.read(playerControllerProvider).speed, 0.5);
    expect(await storage.loadSpeed(), 0.5);

    await ctl.setSpeed(4.0);
    expect(container.read(playerControllerProvider).speed, 2.0);
    expect(await storage.loadSpeed(), 2.0);
  });

  test('预留的片段循环接口支持单句循环与 AB 复读，并自动在终点回跳起点', () async {
    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1);

    await ctl.setSingleCueLoop(
      start: const Duration(seconds: 10),
      end: const Duration(seconds: 14),
      maxRepeats: 2,
    );
    expect(
      container.read(playerControllerProvider).loopRange?.mode,
      LoopMode.singleCue,
    );
    expect(engine.seekHistory.last, const Duration(seconds: 10));

    // 第 1 次到达终点 -> 回跳到起点
    engine.emitPosition(const Duration(seconds: 14));
    await Future<void>.delayed(Duration.zero);
    expect(engine.seekHistory.last, const Duration(seconds: 10));
    expect(container.read(playerControllerProvider).loopRange, isNotNull);

    // 第 2 次到达终点 -> 达到最大次数，自动退出循环不再回跳
    final seekCountBefore = engine.seekHistory.length;
    engine.emitPosition(const Duration(seconds: 14));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(playerControllerProvider).loopRange, isNull);
    expect(engine.seekHistory.length, seekCountBefore);

    // AB 复读（无限循环）可手动取消
    await ctl.setAbLoop(
      start: const Duration(seconds: 20),
      end: const Duration(seconds: 25),
    );
    expect(
      container.read(playerControllerProvider).loopRange?.mode,
      LoopMode.abRepeat,
    );
    engine.emitPosition(const Duration(seconds: 25));
    await Future<void>.delayed(Duration.zero);
    expect(engine.seekHistory.last, const Duration(seconds: 20));

    ctl.clearLoopRange();
    expect(container.read(playerControllerProvider).loopRange, isNull);
  });

  test('删除正在播放的音频时停止播放并清除进度记录', () async {
    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1);
    await ctl.seek(const Duration(seconds: 25));
    expect(await storage.loadPosition(1), const Duration(seconds: 25));

    await ctl.handleMediaDeleted(1);
    expect(container.read(playerControllerProvider).currentTrack, isNull);
    expect(
      container.read(playerControllerProvider).status,
      PlaybackStatus.idle,
    );
    expect(await storage.loadPosition(1), Duration.zero);
  });

  test('点句跳转立即定位到该句起始时间；若原本暂停则自动开始播放', () async {
    const cue = TimedSubtitle(
      idx: 2,
      startMs: 14500,
      endMs: 18000,
      en: 'Practice makes progress.',
      zh: '熟能生巧。',
    );
    final ctl = container.read(playerControllerProvider.notifier);
    await ctl.openTrack(track1, autoPlay: false);
    expect(container.read(playerControllerProvider).playing, isFalse);

    await ctl.seekToCue(cue);

    final state = container.read(playerControllerProvider);
    expect(state.position, const Duration(milliseconds: 14500));
    expect(state.playing, isTrue);
    expect(await storage.loadPosition(1), const Duration(milliseconds: 14500));
  });

  test('字幕显示模式支持切换、持久化以及打开音频时自动恢复（含 M4 盲听态）', () async {
    await storage.saveSubtitleMode(SubtitleDisplayMode.englishOnly);
    final ctl = container.read(playerControllerProvider.notifier);

    await ctl.openTrack(track1, autoPlay: false);
    expect(
      container.read(playerControllerProvider).subtitleMode,
      SubtitleDisplayMode.englishOnly,
    );

    await ctl.setSubtitleMode(SubtitleDisplayMode.chineseOnly);
    expect(
      container.read(playerControllerProvider).subtitleMode,
      SubtitleDisplayMode.chineseOnly,
    );
    expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.chineseOnly);

    await ctl.setSubtitleMode(SubtitleDisplayMode.hidden);
    expect(
      container.read(playerControllerProvider).subtitleMode,
      SubtitleDisplayMode.hidden,
    );
    expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.hidden);
  });

  test('带指定起始时间打开音频（收藏原声回跳）无论是否已加载均精准跳转并开播', () async {
    await storage.savePosition(1, const Duration(seconds: 50));
    final ctl = container.read(playerControllerProvider.notifier);

    // 首次加载时优先使用 startPosition（而非上次记忆的 50s）
    await ctl.openTrack(track1, startPosition: const Duration(seconds: 12));
    expect(
      container.read(playerControllerProvider).position,
      const Duration(seconds: 12),
    );
    expect(container.read(playerControllerProvider).playing, isTrue);

    // 同一音频已加载且暂停时，再次传入新 startPosition 直接跳转并开播（不重复 loadFile）
    await ctl.pause();
    final loadCountBefore = engine.loadCount;
    await ctl.openTrack(track1, startPosition: const Duration(seconds: 28));
    expect(engine.loadCount, loadCountBefore);
    expect(
      container.read(playerControllerProvider).position,
      const Duration(seconds: 28),
    );
    expect(container.read(playerControllerProvider).playing, isTrue);
  });
}
