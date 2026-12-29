import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/player/mini_player_bar.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  const track = PlaybackTrack(
    mediaId: 10,
    title: 'BBC 6 Minute English',
    filePath: '/tmp/bbc.mp3',
    cueCount: 2,
  );

  const sampleCues = [
    TimedSubtitle(
      idx: 0,
      startMs: 0,
      endMs: 4000,
      en: 'Hello from BBC.',
      zh: 'BBC 问候你。',
    ),
    TimedSubtitle(
      idx: 1,
      startMs: 4000,
      endMs: 8000,
      en: 'Today we talk about habits.',
      zh: '今天我们聊一聊习惯。',
    ),
  ];

  testWidgets('播放页展示曲目信息，支持播放/暂停、快进快退与倍速切换', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 180));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(10).overrideWith((ref) async => sampleCues),
          favoritedSentenceStartMsProvider(10)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: track)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('BBC 6 Minute English'), findsWidgets);
    expect(find.text('Hello from BBC.'), findsOneWidget);
    expect(find.text('03:00'), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);

    // 暂停 -> 播放
    await tester.tap(find.byTooltip('暂停'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放'), findsOneWidget);

    await tester.tap(find.byTooltip('播放'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('暂停'), findsOneWidget);

    // 有字幕时切换下一句（第 1 句起点 00:04）
    await tester.tap(find.byTooltip('下一句'));
    await tester.pumpAndSettle();
    expect(find.text('00:04'), findsOneWidget);

    // 打开倍速面板并选择 1.5x
    await tester.tap(find.text('1.0x'));
    await tester.pumpAndSettle();
    expect(find.text('播放倍速'), findsOneWidget);

    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();
    expect(await storage.loadSpeed(), 1.5);
  });

  testWidgets('有正在播放曲目时显示迷你播放条，可切换播放/暂停', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 90));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => ref
                    .read(playerControllerProvider.notifier)
                    .openTrack(track),
                child: const Text('加载'),
              ),
            ),
            bottomNavigationBar: const MiniPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 初始无曲目时不渲染内容
    expect(find.text('BBC 6 Minute English'), findsNothing);

    await tester.tap(find.text('加载'));
    await tester.pumpAndSettle();

    expect(find.text('BBC 6 Minute English'), findsOneWidget);
    expect(find.byTooltip('暂停'), findsOneWidget);

    await tester.tap(find.byTooltip('暂停'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放'), findsOneWidget);
  });

  testWidgets('拖动进度条松手后触发跳转，加载失败时可点击重试恢复', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 100))
      ..shouldFailLoad = true;
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(10).overrideWith((ref) async => const []),
          favoritedSentenceStartMsProvider(10)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: const MaterialApp(home: PlayerPage(initialTrack: track)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('重试'), findsOneWidget);

    engine.shouldFailLoad = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(find.text('重试'), findsNothing);
    expect(find.byTooltip('暂停'), findsOneWidget);

    // 拖动进度条到中点
    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(engine.seekHistory, isNotEmpty);
  });
}
