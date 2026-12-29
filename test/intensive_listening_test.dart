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

  const track = PlaybackTrack(
    mediaId: 1,
    title: 'Intensive Lesson',
    filePath: '/tmp/lesson.mp3',
    cueCount: 4,
  );

  const cues = [
    TimedSubtitle(idx: 0, startMs: 1000, endMs: 4000, en: 'First.', zh: '第一句。'),
    TimedSubtitle(
      idx: 1,
      startMs: 4500,
      endMs: 8000,
      en: 'Second.',
      zh: '第二句。',
    ),
    TimedSubtitle(
      idx: 2,
      startMs: 8000,
      endMs: 12000,
      en: 'Third.',
      zh: '第三句。',
    ),
    TimedSubtitle(
      idx: 3,
      startMs: 12000,
      endMs: 16000,
      en: 'Fourth.',
      zh: '第四句。',
    ),
  ];

  setUp(() {
    engine = FakeAudioEngine(trackDuration: const Duration(seconds: 20));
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

  group('单句循环与次数设置', () {
    test('一键开关当前句循环，支持切换无限 / 3 次 / 5 次', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track);
      await ctl.seek(const Duration(milliseconds: 5200)); // 位于第 1 句内

      await ctl.toggleSingleCueLoop(cues);
      var state = container.read(playerControllerProvider);
      expect(state.loopRange?.mode, LoopMode.singleCue);
      expect(state.loopRange?.start, const Duration(milliseconds: 4500));
      expect(state.loopRange?.end, const Duration(milliseconds: 8000));
      expect(state.loopRange?.maxRepeats, isNull);

      // 切换固定次数为 3 次，当前生效循环同步更新
      ctl.setSingleCueMaxRepeats(3);
      state = container.read(playerControllerProvider);
      expect(state.singleCueMaxRepeats, 3);
      expect(state.loopRange?.maxRepeats, 3);

      // 切换为 5 次
      ctl.setSingleCueMaxRepeats(5);
      expect(container.read(playerControllerProvider).loopRange?.maxRepeats, 5);

      // 再次点击关闭单句循环
      await ctl.toggleSingleCueLoop(cues);
      expect(container.read(playerControllerProvider).loopRange, isNull);
    });

    test('单句循环开启时切到上一句 / 下一句，自动把循环区间切到新句子', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track);
      ctl.setSingleCueMaxRepeats(3);
      await ctl.seek(const Duration(milliseconds: 5000)); // 第 1 句

      await ctl.toggleSingleCueLoop(cues);
      expect(
        container.read(playerControllerProvider).loopRange?.start,
        const Duration(milliseconds: 4500),
      );

      // 切到下一句（第 2 句） -> 循环区间自动跟随并保持 3 次设置
      await ctl.nextCue(cues);
      var state = container.read(playerControllerProvider);
      expect(state.position, const Duration(milliseconds: 8000));
      expect(state.loopRange?.mode, LoopMode.singleCue);
      expect(state.loopRange?.start, const Duration(milliseconds: 8000));
      expect(state.loopRange?.end, const Duration(milliseconds: 12000));
      expect(state.loopRange?.maxRepeats, 3);

      // 切回上一句（第 1 句） -> 循环区间自动切回第 1 句
      await ctl.previousCue(cues);
      state = container.read(playerControllerProvider);
      expect(state.position, const Duration(milliseconds: 4500));
      expect(state.loopRange?.start, const Duration(milliseconds: 4500));
      expect(state.loopRange?.end, const Duration(milliseconds: 8000));
      expect(state.loopRange?.maxRepeats, 3);
    });

    test('单句循环在点击任意字幕时也自动切换循环区间到目标句', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track);
      await ctl.seek(const Duration(milliseconds: 1500));
      await ctl.toggleSingleCueLoop(cues);

      await ctl.seekToCue(cues[3]);
      final state = container.read(playerControllerProvider);
      expect(state.loopRange?.mode, LoopMode.singleCue);
      expect(state.loopRange?.start, const Duration(milliseconds: 12000));
      expect(state.loopRange?.end, const Duration(milliseconds: 16000));
    });
  });

  group('上一句 / 下一句导航', () {
    test('精准跳转到上一句与下一句起点，边界安全且暂停态自动开播', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track, autoPlay: false);

      // 初始在 0ms（首句前），点下一句进入第 0 句并自动开播
      await ctl.nextCue(cues);
      expect(
        container.read(playerControllerProvider).position,
        const Duration(milliseconds: 1000),
      );
      expect(container.read(playerControllerProvider).playing, isTrue);

      // 连续下一句直到末句不越界
      await ctl.nextCue(cues);
      expect(
        container.read(playerControllerProvider).position,
        const Duration(milliseconds: 4500),
      );
      await ctl.nextCue(cues);
      await ctl.nextCue(cues);
      await ctl.nextCue(cues); // 已在末句，仍停留在第 3 句
      expect(
        container.read(playerControllerProvider).position,
        const Duration(milliseconds: 12000),
      );

      // 上一句退回到第 2 句，再退到首句不越界
      await ctl.previousCue(cues);
      expect(
        container.read(playerControllerProvider).position,
        const Duration(milliseconds: 8000),
      );
      await ctl.previousCue(cues);
      await ctl.previousCue(cues);
      await ctl.previousCue(cues); // 已在首句
      expect(
        container.read(playerControllerProvider).position,
        const Duration(milliseconds: 1000),
      );
    });
  });

  group('AB 复读三击交互', () {
    test('第一次设 A 点，第二次设 B 点并立即开始循环，第三次取消', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track);

      // 第 1 次点击：设 A 点（3s）
      await ctl.seek(const Duration(seconds: 3));
      await ctl.handleAbRepeatTap();
      var state = container.read(playerControllerProvider);
      expect(state.abStart, const Duration(seconds: 3));
      expect(state.loopRange, isNull);

      // 第 2 次点击：设 B 点（9s），立即跳回 A 点并开启 AB 循环
      await ctl.seek(const Duration(seconds: 9));
      await ctl.handleAbRepeatTap();
      state = container.read(playerControllerProvider);
      expect(state.abStart, isNull);
      expect(state.loopRange?.mode, LoopMode.abRepeat);
      expect(state.loopRange?.start, const Duration(seconds: 3));
      expect(state.loopRange?.end, const Duration(seconds: 9));
      expect(state.position, const Duration(seconds: 3));
      expect(state.playing, isTrue);

      // 播放到 9s 自动回跳到 3s
      engine.emitPosition(const Duration(seconds: 9));
      await Future<void>.delayed(Duration.zero);
      expect(engine.seekHistory.last, const Duration(seconds: 3));

      // 第 3 次点击：取消 AB 复读
      await ctl.handleAbRepeatTap();
      state = container.read(playerControllerProvider);
      expect(state.abStart, isNull);
      expect(state.loopRange, isNull);
    });

    test('若 B 点早于 A 点自动交换起止点，暂停态设 B 点后自动开播', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track, autoPlay: false);

      await ctl.seek(const Duration(seconds: 10));
      await ctl.handleAbRepeatTap();

      await ctl.seek(const Duration(seconds: 4));
      await ctl.handleAbRepeatTap();

      final state = container.read(playerControllerProvider);
      expect(state.loopRange?.mode, LoopMode.abRepeat);
      expect(state.loopRange?.start, const Duration(seconds: 4));
      expect(state.loopRange?.end, const Duration(seconds: 10));
      expect(state.playing, isTrue);
    });
  });

  group('一键盲听', () {
    test('切换盲听隐藏字幕并记住原显示模式，再次切换精准恢复原模式', () async {
      final ctl = container.read(playerControllerProvider.notifier);
      await ctl.openTrack(track, autoPlay: false);

      await ctl.setSubtitleMode(SubtitleDisplayMode.englishOnly);
      expect(
        container.read(playerControllerProvider).subtitleMode,
        SubtitleDisplayMode.englishOnly,
      );

      // 开启盲听
      await ctl.toggleBlindListening();
      expect(
        container.read(playerControllerProvider).subtitleMode,
        SubtitleDisplayMode.hidden,
      );
      expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.hidden);

      // 关闭盲听 -> 恢复为之前的「仅英文」模式
      await ctl.toggleBlindListening();
      expect(
        container.read(playerControllerProvider).subtitleMode,
        SubtitleDisplayMode.englishOnly,
      );
      expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.englishOnly);
    });
  });
}
