import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/subtitle/subtitle.dart';
import 'package:heartrace/features/favorites/favorite_utils.dart';
import 'package:heartrace/features/library/import_service.dart';
import 'package:heartrace/features/library/sample_data.dart';
import 'package:heartrace/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('内置示例资料生成', () {
    test('内置 MP3 与双语 SRT 资源可读取，且字幕与 8 句常量一致', () async {
      final audio = await rootBundle.load(kSampleAudioAsset);
      expect(audio.lengthInBytes, 488147);

      final raw = await rootBundle.loadString(kSampleSubtitleAsset);
      final parsed = splitBilingual(parseSubtitle(raw));
      expect(parsed, kSampleBilingualCues);
      expect(parsed.length, 8);
      expect(kSampleDurationMs, 40647);
      expect(parsed.last.endMs, lessThanOrEqualTo(kSampleDurationMs));
      expect(kSampleMaterialTitle, contains('听迹'));
      expect(kSampleMaterialTitle, contains('HearTrace'));
    });

    test('SampleDataService 写入示例 MP3 与 8 句双语字幕至本地和数据库', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final docsDir = Directory.systemTemp.createTempSync('heartrace_sample_');
      addTearDown(() async {
        await db.close();
        if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
      });

      final service = SampleDataService(db: db, docsDir: docsDir);
      final mediaId = await service.installSampleMaterial();

      final item = await db.findMedia(mediaId);
      expect(item, isNotNull);
      expect(item!.title, kSampleMaterialTitle);
      expect(item.cueCount, kSampleBilingualCues.length);
      expect(item.audioRelPath.endsWith('.mp3'), isTrue);

      final audioFile = File(p.join(docsDir.path, item.audioRelPath));
      expect(audioFile.existsSync(), isTrue);
      expect(audioFile.lengthSync(), 488147);

      final lines = await db.linesFor(mediaId);
      expect(lines.length, 8);
      for (var i = 0; i < lines.length; i++) {
        expect(lines[i].en, kSampleBilingualCues[i].en);
        expect(lines[i].zh, kSampleBilingualCues[i].zh);
        expect(lines[i].startMs, kSampleBilingualCues[i].startMs);
        expect(lines[i].endMs, kSampleBilingualCues[i].endMs);
        expect(extractEnglishWords(lines[i].en), isNotEmpty);
        if (i > 0) {
          expect(lines[i].startMs, greaterThanOrEqualTo(lines[i - 1].endMs));
        }
      }
    });
  });

  group('异常文件与友好错误提示校验', () {
    late AppDatabase db;
    late Directory docsDir;
    late Directory srcDir;
    late ImportService importService;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      docsDir = Directory.systemTemp.createTempSync('heartrace_imp_docs_');
      srcDir = Directory.systemTemp.createTempSync('heartrace_imp_src_');
      importService = ImportService(db: db, docsDir: docsDir);
    });

    tearDown(() async {
      await db.close();
      if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
      if (srcDir.existsSync()) srcDir.deleteSync(recursive: true);
    });

    test('缺失音频文件抛出友好 ImportException', () async {
      final missing = File(p.join(srcDir.path, 'missing.mp3'));
      await expectLater(
        importService.import(audio: missing),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'message',
            contains('找不到所选音频文件'),
          ),
        ),
      );
    });

    test('空字节损坏音频文件抛出友好 ImportException', () async {
      final emptyAudio = File(p.join(srcDir.path, 'corrupt.mp3'))
        ..writeAsBytesSync(const []);
      await expectLater(
        importService.import(audio: emptyAudio),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'message',
            contains('为空或已损坏'),
          ),
        ),
      );
    });

    test('空字幕文件抛出友好 ImportException 且不写入数据库或残留文件', () async {
      final audio = File(p.join(srcDir.path, 'ok.mp3'))
        ..writeAsBytesSync(const [1, 2, 3, 4]);
      final emptySrt = File(p.join(srcDir.path, 'empty.srt'))
        ..writeAsStringSync('');

      await expectLater(
        importService.import(audio: audio, bilingualSubtitle: emptySrt),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'message',
            contains('内容为空'),
          ),
        ),
      );

      final items = await db.watchMedia().first;
      expect(items, isEmpty);
      expect(Directory(p.join(docsDir.path, 'media')).existsSync(), isFalse);
    });

    test('无法识别格式的字幕文件抛出友好 ImportException', () async {
      final audio = File(p.join(srcDir.path, 'ok.mp3'))
        ..writeAsBytesSync(const [1, 2, 3, 4]);
      final badSrt = File(p.join(srcDir.path, 'broken.srt'))
        ..writeAsStringSync('这不是合法字幕内容\n也没有任何时间戳');

      await expectLater(
        importService.import(audio: audio, bilingualSubtitle: badSrt),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'message',
            contains('格式无法识别'),
          ),
        ),
      );
    });

    test('PlayerController 加载失败时给出友好中文错误提示', () async {
      final engine = FakeAudioEngine()..shouldFailLoad = true;
      final container = ProviderContainer(
        overrides: [audioEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      await container
          .read(playerControllerProvider.notifier)
          .openTrack(
            const PlaybackTrack(
              mediaId: 1,
              title: '损坏音频',
              filePath: '/tmp/broken.mp3',
            ),
          );

      final state = container.read(playerControllerProvider);
      expect(state.status, PlaybackStatus.error);
      expect(state.errorMessage, isNotNull);
      expect(state.errorMessage, contains('音频加载失败'));
    });
  });
}
