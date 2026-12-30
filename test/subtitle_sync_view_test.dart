import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  const trackWithSubs = PlaybackTrack(
    mediaId: 100,
    title: 'Daily English Talk',
    filePath: '/tmp/daily.mp3',
    cueCount: 30,
  );

  const trackNoSubs = PlaybackTrack(
    mediaId: 101,
    title: 'Pure Audio Podcast',
    filePath: '/tmp/pure.mp3',
    cueCount: 0,
  );

  List<TimedSubtitle> buildLongCues(int count) => List.generate(
    count,
    (i) => TimedSubtitle(
      idx: i,
      startMs: i * 4000,
      endMs: (i + 1) * 4000,
      en: 'English sentence number $i for listening practice.',
      zh: '第 $i 句中文翻译，用于精听对照。',
    ),
  );

  testWidgets('实时进度流驱动当前句高亮，并支持切换双语 / 仅英文 / 仅中文', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 120));
    final storage = InMemoryPlaybackStorage();
    final cues = buildLongCues(5);
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(100).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(100)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 默认双语模式：中英文同时显示
    expect(find.text(cues[0].en), findsOneWidget);
    expect(find.text(cues[0].zh), findsOneWidget);

    // 进度推进到第 2 句（8500ms） -> 第 2 句高亮（Semantics.selected == true）
    engine.emitPosition(const Duration(milliseconds: 8500));
    await tester.pumpAndSettle();

    final cue2Semantics = tester.getSemantics(
      find.byKey(const ValueKey('subtitle_cue_2')),
    );
    expect(cue2Semantics.flagsCollection.isSelected, Tristate.isTrue);

    final cue1Semantics = tester.getSemantics(
      find.byKey(const ValueKey('subtitle_cue_1')),
    );
    expect(cue1Semantics.flagsCollection.isSelected, Tristate.isFalse);

    // 切换到「仅英文」
    await tester.tap(find.text('仅英文'));
    await tester.pumpAndSettle();
    expect(find.text(cues[2].en), findsOneWidget);
    expect(find.text(cues[2].zh), findsNothing);

    // 切换到「仅中文」
    await tester.tap(find.text('仅中文'));
    await tester.pumpAndSettle();
    expect(find.text(cues[2].en), findsNothing);
    expect(find.text(cues[2].zh), findsOneWidget);
  });

  testWidgets('暂停状态下点击任意字幕立即跳转到该句起点并开始播放', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 120));
    final storage = InMemoryPlaybackStorage();
    final cues = buildLongCues(5);
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(100).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(100)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 先暂停
    await tester.tap(find.byTooltip('暂停'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放'), findsOneWidget);

    // 点击第 3 句（startMs = 12000）；激活句底部新增操作栏后先确保目标句滚入可视区再点按。
    final cue3 = find.byKey(const ValueKey('subtitle_cue_3'));
    await tester.ensureVisible(cue3);
    await tester.pumpAndSettle();
    await tester.tap(cue3);
    await tester.pumpAndSettle();

    expect(engine.seekHistory.last, const Duration(milliseconds: 12000));
    expect(find.byTooltip('暂停'), findsOneWidget);
  });

  testWidgets('用户手动滑动字幕暂停自动滚动，显示「回到当前句」并点击恢复跟随', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 200));
    final storage = InMemoryPlaybackStorage();
    final cues = buildLongCues(30);
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(100).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(100)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 播放到第 1 句，初始处于自动跟随，不显示「回到当前句」
    engine.emitPosition(const Duration(milliseconds: 4500));
    await tester.pumpAndSettle();
    expect(find.text('回到当前句'), findsNothing);

    // 用户手动向下翻看后续字幕
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();

    // 应暂停自动滚动并出现「回到当前句」按钮
    expect(find.text('回到当前句'), findsOneWidget);

    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final offsetAfterUserDrag = scrollable.position.pixels;
    expect(offsetAfterUserDrag, greaterThan(100));

    // 播放推进到第 2 句时，因已暂停自动滚动，不抢用户屏幕
    engine.emitPosition(const Duration(milliseconds: 8500));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, closeTo(offsetAfterUserDrag, 1.0));

    // 点击「回到当前句」恢复跟随，按钮消失并滚回当前句附近
    await tester.tap(find.text('回到当前句'));
    await tester.pumpAndSettle();
    expect(find.text('回到当前句'), findsNothing);
    expect(find.byKey(const ValueKey('subtitle_cue_2')), findsOneWidget);
  });

  testWidgets('未导入字幕的音频在播放页给出清晰友好提示', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 120));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(101).overrideWith((ref) async => const []),
          favoritedSentenceStartMsProvider(101)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackNoSubs)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无字幕'), findsOneWidget);
  });

  testWidgets('M4 预留的盲听模式可隐藏字幕并一键恢复显示', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 120));
    final storage = InMemoryPlaybackStorage();
    await storage.saveSubtitleMode(SubtitleDisplayMode.hidden);
    final cues = buildLongCues(3);
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(100).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(100)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('盲听模式'), findsOneWidget);
    expect(find.text(cues[0].en), findsNothing);

    await tester.tap(find.text('显示字幕'));
    await tester.pumpAndSettle();
    expect(find.text(cues[0].en), findsOneWidget);
  });

  testWidgets('大幅拖动进度跳到屏幕外远处的字幕时，自动滚动将其定位到可视区域', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 200));
    final storage = InMemoryPlaybackStorage();
    final cues = buildLongCues(30);
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(100).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(100)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 第 25 句初始在屏幕外，尚未挂载
    expect(find.byKey(const ValueKey('subtitle_cue_25')), findsNothing);

    // 进度大幅跳到第 25 句（101000ms）
    engine.emitPosition(const Duration(milliseconds: 101000));
    await tester.pumpAndSettle();

    // 应已自动滚动并将第 25 句带入视口且高亮
    expect(find.byKey(const ValueKey('subtitle_cue_25')), findsOneWidget);
    final cue25Semantics = tester.getSemantics(
      find.byKey(const ValueKey('subtitle_cue_25')),
    );
    expect(cue25Semantics.flagsCollection.isSelected, Tristate.isTrue);
  });
}
