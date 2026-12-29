import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/features/library/builtin_materials.dart';
import 'package:path/path.dart' as p;

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this._data);

  final Map<String, ByteData> _data;

  @override
  Future<ByteData> load(String key) async {
    final hit = _data[key];
    if (hit == null) {
      throw FlutterError('Asset not found: $key');
    }
    return hit;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BuiltinMaterial catalog', () {
    test('defines 6 CEFR levels A1-C2 with unique IDs and 7 cues each', () {
      expect(kBuiltinMaterials.length, 6);
      expect(kBuiltinMaterials.map((m) => m.level).toList(), [
        'A1',
        'A2',
        'B1',
        'B2',
        'C1',
        'C2',
      ]);
      expect(kBuiltinMaterials.map((m) => m.id).toSet().length, 6);
      for (final m in kBuiltinMaterials) {
        expect(m.title.trim(), isNotEmpty);
        expect(m.summary.trim(), isNotEmpty);
        expect(m.cueCount, 7);
        expect(m.durationSec, greaterThan(0));
        expect(m.audioAsset, 'assets/builtin/${m.id}.mp3');
        expect(m.subtitleAsset, 'assets/builtin/${m.id}.srt');
      }
    });
  });

  group('BuiltinMaterialsService', () {
    late AppDatabase db;
    late Directory docsDir;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      docsDir = Directory.systemTemp.createTempSync('heartrace_builtin_');
    });

    tearDown(() async {
      await db.close();
      if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
    });

    test('isInstalled matches audioRelPath prefix, never title alone', () {
      final service = BuiltinMaterialsService(db: db, docsDir: docsDir);
      final a1 = kBuiltinMaterials.first;

      final sameTitleImported = MediaItem(
        id: 1,
        title: a1.title,
        audioRelPath: 'media/123456/audio.mp3',
        cueCount: 7,
        createdAt: DateTime(2026),
      );
      expect(service.isInstalled(a1, [sameTitleImported]), isFalse);

      final builtinInstalled = MediaItem(
        id: 2,
        title: 'Renamed title',
        audioRelPath: 'media/builtin_${a1.id}_999999/audio.mp3',
        cueCount: 7,
        createdAt: DateTime(2026),
      );
      expect(service.isInstalled(a1, [builtinInstalled]), isTrue);
    });

    test('install copies MP3 and inserts 7 bilingual subtitle lines', () async {
      final a1 = kBuiltinMaterials.first;
      final service = BuiltinMaterialsService(db: db, docsDir: docsDir);

      final mediaId = await service.install(a1);
      final item = await db.findMedia(mediaId);
      expect(item, isNotNull);
      expect(item!.title, a1.title);
      expect(item.cueCount, 7);
      expect(item.audioRelPath, contains('builtin_${a1.id}_'));

      final file = File(p.join(docsDir.path, item.audioRelPath));
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(10000));

      final lines = await db.linesFor(mediaId);
      expect(lines.length, 7);
      for (var i = 0; i < lines.length; i++) {
        expect(lines[i].en, isNotEmpty);
        expect(lines[i].zh, isNotEmpty);
        if (i > 0) {
          expect(lines[i].startMs, greaterThanOrEqualTo(lines[i - 1].endMs));
        }
      }
    });

    test(
      'install cleans up directory and inserts nothing on missing asset',
      () async {
        final a1 = kBuiltinMaterials.first;
        final service = BuiltinMaterialsService(
          db: db,
          docsDir: docsDir,
          bundle: _FakeBundle({}),
        );

        await expectLater(service.install(a1), throwsA(isA<FlutterError>()));
        expect(await db.watchMedia().first, isEmpty);
        final mediaDir = Directory(p.join(docsDir.path, 'media'));
        if (mediaDir.existsSync()) {
          expect(mediaDir.listSync(), isEmpty);
        }
      },
    );

    test(
      'install cleans up directory and throws when SRT has 0 cues',
      () async {
        final a1 = kBuiltinMaterials.first;
        final service = BuiltinMaterialsService(
          db: db,
          docsDir: docsDir,
          bundle: _FakeBundle({
            a1.audioAsset: ByteData.sublistView(
              Uint8List.fromList([1, 2, 3, 4]),
            ),
            a1.subtitleAsset: ByteData.sublistView(
              Uint8List.fromList('   '.codeUnits),
            ),
          }),
        );

        await expectLater(service.install(a1), throwsA(isA<StateError>()));
        expect(await db.watchMedia().first, isEmpty);
        final mediaDir = Directory(p.join(docsDir.path, 'media'));
        if (mediaDir.existsSync()) {
          expect(mediaDir.listSync(), isEmpty);
        }
      },
    );

    test(
      'installAll skips already installed and allows reinstall after delete',
      () async {
        final service = BuiltinMaterialsService(db: db, docsDir: docsDir);
        final a1 = kBuiltinMaterials.first;

        await service.install(a1);
        final existing = await db.watchMedia().first;
        expect(existing.length, 1);

        final added = await service.installAll(existing);
        expect(added, 5);

        final allItems = await db.watchMedia().first;
        expect(allItems.length, 6);

        // Delete one item and verify it can be re-added alone.
        final target = allItems.firstWhere(
          (m) => m.audioRelPath.contains('builtin_${a1.id}_'),
        );
        await db.deleteMedia(target.id);
        final afterDelete = await db.watchMedia().first;
        expect(service.isInstalled(a1, afterDelete), isFalse);

        final readded = await service.installAll(afterDelete);
        expect(readded, 1);
        expect((await db.watchMedia().first).length, 6);
      },
    );
  });
}
