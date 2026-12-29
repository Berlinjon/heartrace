import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/features/library/builtin_materials.dart';
import 'package:heartrace/features/library/builtin_materials_page.dart';
import 'package:heartrace/features/library/library_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:material_ui/material_ui.dart';

class _TinyBuiltinBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('.mp3')) {
      return ByteData.sublistView(Uint8List.fromList([0, 1, 2, 3, 4, 5, 6, 7]));
    }
    if (key.endsWith('.srt')) {
      const srt = '1\n00:00:00,100 --> 00:00:02,000\nHello world.\n你好世界。\n';
      return ByteData.sublistView(Uint8List.fromList(utf8.encode(srt)));
    }
    throw FlutterError('Asset not found: $key');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Directory docsDir;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    docsDir = Directory.systemTemp.createTempSync('heartrace_builtin_ui_');
  });

  tearDown(() async {
    await db.close();
    if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        docsDirProvider.overrideWith((_) async => docsDir),
        builtinMaterialsServiceProvider.overrideWith(
          (_) async => BuiltinMaterialsService(
            db: db,
            docsDir: docsDir,
            bundle: _TinyBuiltinBundle(),
          ),
        ),
      ],
      child: MaterialApp(home: child),
    );
  }

  Future<void> disposeTree(WidgetTester tester) async {
    // 卸载包含 Drift 流监听的页面并排空零时长定时器
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<void> waitForText(WidgetTester tester, String text) async {
    for (var i = 0; i < 40; i++) {
      if (find.text(text).evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('LibraryPage empty state opens BuiltinMaterialsPage', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const LibraryPage()));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('load_sample_material_btn')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('empty_browse_builtin_btn')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('empty_browse_builtin_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(BuiltinMaterialsPage), findsOneWidget);
    for (final m in kBuiltinMaterials) {
      await tester.scrollUntilVisible(
        find.text(m.title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(m.level), findsOneWidget);
      expect(find.text(m.title), findsOneWidget);
    }

    await disposeTree(tester);
  });

  testWidgets('LibraryPage AppBar button opens BuiltinMaterialsPage', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const LibraryPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_builtin_materials_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(BuiltinMaterialsPage), findsOneWidget);
    await disposeTree(tester);
  });

  testWidgets('single add and add all update installed states', (tester) async {
    await tester.pumpWidget(wrap(const BuiltinMaterialsPage()));
    await tester.pumpAndSettle();

    final a1Btn = find.byKey(const ValueKey('builtin_add_a1_coffee_shop'));
    expect(a1Btn, findsOneWidget);

    await tester.tap(a1Btn);
    await waitForText(tester, '已添加');

    expect(find.text('已添加到资料库'), findsOneWidget);
    expect(find.text('已添加'), findsOneWidget);
    final mediaDir = Directory('${docsDir.path}/media');
    expect(mediaDir.listSync().length, 1);

    final addAllBtn = find.byKey(const ValueKey('builtin_add_all_btn'));
    await tester.tap(addAllBtn);
    await waitForText(tester, '已全部添加');

    expect(mediaDir.listSync().length, 6);
    expect(find.text('已全部添加'), findsOneWidget);
    final btnWidget = tester.widget<TextButton>(addAllBtn);
    expect(btnWidget.onPressed, isNull);

    await disposeTree(tester);
  });
}
