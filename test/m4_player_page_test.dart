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
    mediaId: 200,
    title: 'TED Listening Practice',
    filePath: '/tmp/ted.mp3',
    cueCount: 3,
  );

  const trackNoSubs = PlaybackTrack(
    mediaId: 201,
    title: 'Audio Only Episode',
    filePath: '/tmp/audio_only.mp3',
    cueCount: 0,
  );

  const cues = [
    TimedSubtitle(
      idx: 0,
      startMs: 1000,
      endMs: 5000,
      en: 'First sentence.',
      zh: '第一句。',
    ),
    TimedSubtitle(
      idx: 1,
      startMs: 5000,
      endMs: 9000,
      en: 'Second sentence.',
      zh: '第二句。',
    ),
    TimedSubtitle(
      idx: 2,
      startMs: 9000,
      endMs: 14000,
      en: 'Third sentence.',
      zh: '第三句。',
    ),
  ];

  testWidgets('有字幕时显示上一句/下一句按钮，无字幕时保持快退/快进 5 秒', (tester) async {
    final engine1 = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage1 = InMemoryPlaybackStorage();
    addTearDown(engine1.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine1),
          playbackStorageProvider.overrideWithValue(storage1),
          mediaSubtitlesProvider(200).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(200)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('上一句'), findsOneWidget);
    expect(find.byTooltip('下一句'), findsOneWidget);
    expect(find.byTooltip('快退 5 秒'), findsNothing);
    expect(find.byTooltip('快进 5 秒'), findsNothing);

    await tester.tap(find.byTooltip('下一句'));
    await tester.pumpAndSettle();
    expect(engine1.seekHistory.last, const Duration(milliseconds: 1000));

    await tester.tap(find.byTooltip('下一句'));
    await tester.pumpAndSettle();
    expect(engine1.seekHistory.last, const Duration(milliseconds: 5000));

    await tester.tap(find.byTooltip('上一句'));
    await tester.pumpAndSettle();
    expect(engine1.seekHistory.last, const Duration(milliseconds: 1000));
  });

  testWidgets('无字幕音频保留快退/快进 5 秒按钮，且 AB 复读仍可用', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(201).overrideWith((ref) async => const []),
          favoritedSentenceStartMsProvider(201)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackNoSubs)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('快退 5 秒'), findsOneWidget);
    expect(find.byTooltip('快进 5 秒'), findsOneWidget);
    expect(find.byTooltip('上一句'), findsNothing);
    expect(find.text('AB 复读'), findsOneWidget);
  });

  testWidgets('单句循环支持一键开关、切换 3 次/5 次/无限，切句时循环自动跟随', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(200).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(200)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 播放到第 0 句并开启单句循环
    engine.emitPosition(const Duration(milliseconds: 2000));
    await tester.pumpAndSettle();

    await tester.tap(find.text('单句循环'));
    await tester.pumpAndSettle();

    expect(find.text('单句 ∞'), findsOneWidget);
    expect(find.text('3次'), findsOneWidget);
    expect(find.text('5次'), findsOneWidget);
    expect(find.textContaining('00:01–00:05'), findsOneWidget);

    // 切换为 3 次
    await tester.tap(find.text('3次'));
    await tester.pumpAndSettle();
    expect(find.text('单句 ×3'), findsOneWidget);

    // 切到下一句（第 1 句 00:05–00:09），循环区间自动切到新句子
    await tester.tap(find.byTooltip('下一句'));
    await tester.pumpAndSettle();
    expect(find.textContaining('00:05–00:09'), findsOneWidget);

    // 再次点击关闭单句循环
    await tester.tap(find.text('单句 ×3'));
    await tester.pumpAndSettle();
    expect(find.text('单句循环'), findsOneWidget);
  });

  testWidgets('AB 复读三击交互并在界面清晰标出 A-B 区间', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(200).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(200)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 第 1 次点击：设 A 点（00:03）
    engine.emitPosition(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AB 复读'));
    await tester.pumpAndSettle();
    expect(find.text('设 B 点'), findsOneWidget);
    expect(find.byKey(const ValueKey('ab_range_indicator')), findsOneWidget);

    // 第 2 次点击：设 B 点（00:11）并立即循环
    engine.emitPosition(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设 B 点'));
    await tester.pumpAndSettle();
    expect(find.text('取消 AB'), findsOneWidget);
    expect(find.textContaining('A 00:03 – B 00:11'), findsOneWidget);
    expect(engine.seekHistory.last, const Duration(seconds: 3));

    // 第 3 次点击：取消 AB 复读
    await tester.tap(find.text('取消 AB'));
    await tester.pumpAndSettle();
    expect(find.text('AB 复读'), findsOneWidget);
    expect(find.byKey(const ValueKey('ab_range_indicator')), findsNothing);
  });

  testWidgets('一键盲听隐藏字幕期间精听控制全部正常可用，并可一键恢复原模式', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(200).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(200)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: trackWithSubs)),
      ),
    );
    await tester.pumpAndSettle();

    // 先切到「仅英文」
    await tester.tap(find.text('仅英文'));
    await tester.pumpAndSettle();
    expect(find.text(cues[0].en), findsOneWidget);
    expect(find.text(cues[0].zh), findsNothing);

    // 一键开启盲听
    await tester.tap(find.text('盲听'));
    await tester.pumpAndSettle();
    expect(find.text('盲听模式'), findsOneWidget);
    expect(find.text(cues[0].en), findsNothing);
    expect(find.text('看字幕'), findsOneWidget);

    // 盲听时上一句/下一句、单句循环、AB 复读均正常可用
    await tester.tap(find.byTooltip('下一句'));
    await tester.pumpAndSettle();
    expect(engine.seekHistory.last, const Duration(milliseconds: 1000));

    await tester.tap(find.text('单句循环'));
    await tester.pumpAndSettle();
    expect(find.text('单句 ∞'), findsOneWidget);

    await tester.tap(find.text('AB 复读'));
    await tester.pumpAndSettle();
    expect(find.text('设 B 点'), findsOneWidget);

    // 一键偷看字幕 -> 恢复为之前选中的「仅英文」
    await tester.tap(find.text('看字幕'));
    await tester.pumpAndSettle();
    expect(find.text(cues[0].en), findsOneWidget);
    expect(find.text(cues[0].zh), findsNothing);
  });
}
