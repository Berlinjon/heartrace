import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:heartrace/app/app.dart';
import 'package:heartrace/core/database/app_database.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/settings/storage_usage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/library/library_page.dart';
import 'package:heartrace/features/library/library_providers.dart';
import 'package:heartrace/features/library/sample_data.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/player/subtitle_sync_view.dart';
import 'package:heartrace/features/settings/open_source_licenses.dart';
import 'package:heartrace/features/settings/settings_page.dart';
import 'package:heartrace/features/settings/settings_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  testWidgets('设置页展示偏好、存储、版本号，并支持跳转隐私政策与开源许可证', (tester) async {
    final settingsStorage = InMemoryAppSettingsStorage();
    final engine = FakeAudioEngine();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          appSettingsStorageProvider.overrideWithValue(settingsStorage),
          mediaStorageUsageProvider.overrideWith(
            (ref) async => const StorageUsageSummary(
              totalBytes: 2 * 1024 * 1024,
              fileCount: 3,
            ),
          ),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('偏好设置'), findsOneWidget);

    // 切换倍速、字幕模式、字幕字号和主题
    await tester.tap(find.byKey(const ValueKey('settings_speed_1.5')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        ValueKey('settings_sub_${SubtitleDisplayMode.englishOnly.storageKey}'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('大'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    final saved = settingsStorage.loadSync();
    expect(saved.defaultSpeed, 1.5);
    expect(saved.defaultSubtitleMode, SubtitleDisplayMode.englishOnly);
    expect(saved.subtitleFontSize, SubtitleFontSize.large);
    expect(saved.themeMode, ThemeMode.dark);

    // 新增「跟读与评分」后存储区块可能落在默认视口之外，需滚动后再断言。
    await tester.scrollUntilVisible(
      find.text('2.0 MB（3 个文件）'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('存储管理'), findsOneWidget);
    expect(find.text('2.0 MB（3 个文件）'), findsOneWidget);

    // 向下滚动查看关于与合规
    await tester.scrollUntilVisible(
      find.text('开源组件许可证'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('v$kAppVersionDisplay'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text('开源组件许可证'), findsOneWidget);

    // 进入隐私政策页
    await tester.tap(find.text('隐私政策'));
    await tester.pumpAndSettle();
    expect(find.textContaining('纯本地离线运行'), findsWidgets);
    expect(
      find.textContaining('不向 HearTrace 服务器上传您的音频、字幕或个人数据'),
      findsOneWidget,
    );

    // 返回设置页再进入开源组件许可证页
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('开源组件许可证'));
    await tester.pumpAndSettle();
    expect(find.text(kOpenSourceLicenses.first.name), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('查看完整 Flutter 系统许可证声明'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('查看完整 Flutter 系统许可证声明'), findsOneWidget);
  });

  testWidgets('主题模式设置实时作用于 HearTraceApp', (tester) async {
    final settingsStorage = InMemoryAppSettingsStorage(
      const AppSettings(themeMode: ThemeMode.dark),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsStorageProvider.overrideWithValue(settingsStorage),
          mediaListProvider.overrideWith((ref) => Stream.value([])),
          favoritesListProvider.overrideWith((ref) => Stream.value([])),
          mediaStorageUsageProvider.overrideWith(
            (ref) async => StorageUsageSummary.empty,
          ),
        ],
        child: const HearTraceApp(),
      ),
    );
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(app.darkTheme, isNotNull);
  });

  testWidgets('字幕字号设置（小 / 大）实时改变字幕渲染字体大小', (tester) async {
    const cues = [
      TimedSubtitle(
        idx: 0,
        startMs: 0,
        endMs: 4000,
        en: 'Hello listening world.',
        zh: '你好，精听世界。',
      ),
    ];

    Future<double> measureEnFontSize(SubtitleFontSize size) async {
      final storage = InMemoryAppSettingsStorage(
        AppSettings(subtitleFontSize: size),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appSettingsStorageProvider.overrideWithValue(storage),
            playbackPositionStreamProvider.overrideWith(
              (ref) => Stream.value(const Duration(seconds: 1)),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SubtitleSyncView(
                cues: cues,
                mode: SubtitleDisplayMode.bilingual,
                onCueTap: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final textWidget = tester.widget<Text>(
        find.text('Hello listening world.'),
      );
      return textWidget.style!.fontSize!;
    }

    final smallSize = await measureEnFontSize(SubtitleFontSize.small);
    final largeSize = await measureEnFontSize(SubtitleFontSize.large);
    expect(largeSize, greaterThan(smallSize));
  });

  testWidgets('空资料库点击「加载示例资料」一键写入并展示示例音频', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final docsDir = Directory.systemTemp.createTempSync('heartrace_m6_lib_');
    addTearDown(() async {
      await db.close();
      if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => docsDir),
        ],
        child: const MaterialApp(home: LibraryPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有音频，点右下角「导入」添加'), findsOneWidget);
    expect(find.text('加载示例资料'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('load_sample_material_btn')));
      // 等待内置 MP3 写盘与 Drift 入库完成
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();

    expect(find.text(kSampleMaterialTitle), findsOneWidget);
    expect(find.text('8 句字幕'), findsOneWidget);

    // 卸载包含 Drift 流监听的页面并排空零时长定时器
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('资料库点击已丢失音频文件时友好提示而不崩溃', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final docsDir = Directory.systemTemp.createTempSync(
      'heartrace_m6_missing_',
    );
    addTearDown(() async {
      await db.close();
      if (docsDir.existsSync()) docsDir.deleteSync(recursive: true);
    });

    await tester.runAsync(() async {
      await db.insertMediaWithLines(
        title: '缺失文件的音频',
        audioRelPath: 'media/nonexistent/audio.mp3',
        lines: (_) => const [],
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          docsDirProvider.overrideWith((ref) async => docsDir),
        ],
        child: const MaterialApp(home: LibraryPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('缺失文件的音频'));
    await tester.pumpAndSettle();

    expect(find.text('音频文件已丢失，可左滑删除后重新导入'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
