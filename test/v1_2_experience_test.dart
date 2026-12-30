import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/recording/voice_recorder_service.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/player/shadowing_practice_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'fake_audio_engine.dart';

class _FakeVoiceRecorder implements VoiceRecorderService {
  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> isRecording() async => false;

  @override
  Future<String> start({String? fileNamePrefix}) async =>
      '/tmp/${fileNamePrefix ?? 'clip'}.wav';

  @override
  Future<VoiceRecordingClip?> stop() async => null;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> deleteClip(String filePath) async {}

  @override
  Future<void> dispose() async {}
}

class _FakeFavoriteClipPlayer implements FavoriteClipPlayer {
  String? lastFilePath;
  Duration? lastStart;
  Duration? lastEnd;
  int stopCalls = 0;
  Completer<void>? _activePlay;

  @override
  Future<void> playClip({
    required String filePath,
    required Duration start,
    required Duration end,
  }) {
    lastFilePath = filePath;
    lastStart = start;
    lastEnd = end;
    _activePlay = Completer<void>();
    return _activePlay!.future;
  }

  void completePlayback() {
    if (_activePlay != null && !_activePlay!.isCompleted) {
      _activePlay!.complete();
    }
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    completePlayback();
  }

  @override
  Future<void> dispose() async {
    completePlayback();
  }
}

void main() {
  late AppDatabase db;
  late Directory tmpDir;
  late FakeAudioEngine engine;
  late InMemoryPlaybackStorage storage;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    tmpDir = Directory.systemTemp.createTempSync('heartrace_v1_2_ui');
    engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    storage = InMemoryPlaybackStorage();
  });

  tearDown(() async {
    await engine.dispose();
    await db.close();
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  Future<({int mediaId, String filePath, PlaybackTrack track})>
  seedTwoCueMedia() async {
    final audioDir = Directory(p.join(tmpDir.path, 'media', '1'))
      ..createSync(recursive: true);
    final file = File(p.join(audioDir.path, 'audio.mp3'))
      ..writeAsStringSync('fake-mp3');

    final id = await db.insertMediaWithLines(
      title: 'Shadowing Demo',
      audioRelPath: 'media/1/audio.mp3',
      lines: (mediaId) => [
        SubtitleLinesCompanion.insert(
          mediaId: mediaId,
          idx: 0,
          startMs: 1000,
          endMs: 5000,
          en: const Value('First sentence for active listening.'),
          zh: const Value('第一句用于精听练习。'),
        ),
        SubtitleLinesCompanion.insert(
          mediaId: mediaId,
          idx: 1,
          startMs: 6000,
          endMs: 10000,
          en: const Value('Second sentence for shadowing.'),
          zh: const Value('第二句用于连续跟读。'),
        ),
      ],
    );
    return (
      mediaId: id,
      filePath: file.path,
      track: PlaybackTrack(
        mediaId: id,
        title: 'Shadowing Demo',
        filePath: file.path,
        cueCount: 2,
      ),
    );
  }

  testWidgets('当前激活句在句底展示胶囊操作栏，且盲听模式支持按住偷看当前句', (tester) async {
    final seeded = (await tester.runAsync(seedTwoCueMedia))!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => tmpDir),
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(home: PlayerPage(initialTrack: seeded.track)),
      ),
    );
    await tester.pumpAndSettle();

    // 跳转到第 0 句使其激活
    engine.emitPosition(const Duration(milliseconds: 2000));
    await tester.pumpAndSettle();

    // 激活句显示底部胶囊操作栏（跟读 / 收词 / 收藏）
    expect(find.byKey(const ValueKey('shadowing_btn_0')), findsOneWidget);
    expect(find.text('跟读'), findsOneWidget);
    expect(find.text('收词'), findsOneWidget);
    expect(find.byKey(const ValueKey('shadowing_btn_1')), findsNothing);

    // 切换到盲听模式
    await tester.tap(find.text('盲听'));
    await tester.pumpAndSettle();
    expect(find.text('盲听模式'), findsOneWidget);
    expect(find.byKey(const ValueKey('blind_peek_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('blind_peek_card')), findsNothing);

    // 按住偷看当前句：显示当前句中英字幕
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('blind_peek_btn'))),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('blind_peek_card')), findsOneWidget);
    expect(find.text('First sentence for active listening.'), findsOneWidget);
    expect(find.text('第一句用于精听练习。'), findsOneWidget);

    // 松手恢复盲听隐藏
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('blind_peek_card')), findsNothing);
    expect(find.text('盲听模式'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('跟读面板支持上一句 / 下一句连续切句刷题', (tester) async {
    const cues = [
      TimedSubtitle(
        idx: 0,
        startMs: 1000,
        endMs: 5000,
        en: 'First sentence for shadowing.',
        zh: '第一句跟读文本。',
      ),
      TimedSubtitle(
        idx: 1,
        startMs: 6000,
        endMs: 10000,
        en: 'Second sentence for shadowing.',
        zh: '第二句跟读文本。',
      ),
    ];
    const track = PlaybackTrack(
      mediaId: 1,
      title: 'Shadowing Demo',
      filePath: '/tmp/demo.mp3',
      cueCount: 2,
    );

    TimedSubtitle? changedTo;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: ShadowingPracticeSheet(
              track: track,
              cue: cues.first,
              clipStart: const Duration(milliseconds: 1000),
              clipEnd: const Duration(milliseconds: 5000),
              cues: cues,
              initialIndex: 0,
              recorder: _FakeVoiceRecorder(),
              onCueChanged: (cue) => changedTo = cue,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('第 1 / 2 句'), findsOneWidget);
    expect(find.text('First sentence for shadowing.'), findsOneWidget);

    // 点击「下一句」切换到第 2 句
    await tester.tap(find.byKey(const ValueKey('shadowing_next_cue_btn')));
    await tester.pumpAndSettle();

    expect(find.text('第 2 / 2 句'), findsOneWidget);
    expect(find.text('Second sentence for shadowing.'), findsOneWidget);
    expect(changedTo?.idx, 1);

    // 点击「上一句」切回第 1 句
    await tester.tap(find.byKey(const ValueKey('shadowing_prev_cue_btn')));
    await tester.pumpAndSettle();

    expect(find.text('第 1 / 2 句'), findsOneWidget);
    expect(find.text('First sentence for shadowing.'), findsOneWidget);
    expect(changedTo?.idx, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('收藏页支持原地播放与停止原声切片', (tester) async {
    final seeded = (await tester.runAsync(seedTwoCueMedia))!;
    final favId = (await tester.runAsync(() async {
      await db.toggleSentenceFavorite(
        mediaId: seeded.mediaId,
        mediaTitle: 'Shadowing Demo',
        startMs: 6000,
        endMs: 10000,
        en: 'Second sentence for shadowing.',
        zh: '第二句用于连续跟读。',
      );
      final list = await db.watchFavorites().first;
      return list.single.id;
    }))!;

    final fakeClipPlayer = _FakeFavoriteClipPlayer();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => tmpDir),
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(home: FavoritesPage(clipPlayer: fakeClipPlayer)),
      ),
    );
    await tester.pumpAndSettle();

    final playBtn = find.byKey(ValueKey('fav_play_$favId'));
    expect(playBtn, findsOneWidget);

    // 点击原地播放按钮
    await tester.tap(playBtn);
    await tester.pump();
    await tester.pump();

    expect(fakeClipPlayer.lastFilePath, seeded.filePath);
    expect(fakeClipPlayer.lastStart, const Duration(milliseconds: 6000));
    expect(fakeClipPlayer.lastEnd, const Duration(milliseconds: 10000));
    expect(find.byTooltip('停止试听'), findsOneWidget);

    // 再次点击停止试听
    await tester.tap(playBtn);
    await tester.pumpAndSettle();

    expect(fakeClipPlayer.stopCalls, 1);
    expect(find.byTooltip('原地试听原声'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
