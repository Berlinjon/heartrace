import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tingjian/core/audio/audio_models.dart';
import 'package:tingjian/core/database/app_database.dart';
import 'package:tingjian/features/favorites/favorite_utils.dart';
import 'package:tingjian/features/library/import_service.dart';
import 'package:tingjian/features/library/sample_data.dart';
import 'package:tingjian/features/player/player_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  group('内置示例资料生成', () {
    test('buildSampleWavBytes 生成合法的 16-bit PCM WAV 字节流', () {
      final wav = buildSampleWavBytes(sampleRate: 8000, durationSeconds: 2);
      // 44 字节头部 + 8000 * 2 * 2 字节采样数据
      expect(wav.length, 44 + 8000 * 2 * 2);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');

      final bd = ByteData.sublistView(wav);
      expect(bd.getUint16(20, Endian.little), 1); // PCM
      expect(bd.getUint16(22, Endian.little), 1); // Mono
      expect(bd.getUint32(24, Endian.little), 8000);
      expect(bd.getUint16(34, Endian.little), 16);

      // 验证非全静音波形
      var nonZeroSamples = 0;
      for (var i = 44; i + 1 < wav.length; i += 2) {
        if (bd.getInt16(i, Endian.little) != 0) nonZeroSamples++;
      }
      expect(nonZeroSamples, greaterThan(1000));
    });

    test('SampleDataService 写入示例音频与 6 句双语字幕至本地和数据库', () async {
      final db = AppDatabase(NativeDatabase.memory());
      final docsDir = Directory.systemTemp.createTempSync('tingjian_sample_');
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

      final audioFile = File(p.join(docsDir.path, item.audioRelPath));
      expect(audioFile.existsSync(), isTrue);
      expect(audioFile.lengthSync(), greaterThan(44));

      final lines = await db.linesFor(mediaId);
      expect(lines.length, 6);
      for (var i = 0; i < lines.length; i++) {
        expect(lines[i].en.trim(), isNotEmpty);
        expect(lines[i].zh.trim(), isNotEmpty);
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
      docsDir = Directory.systemTemp.createTempSync('tingjian_imp_docs_');
      srcDir = Directory.systemTemp.createTempSync('tingjian_imp_src_');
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
