import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/settings/storage_usage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';

import 'fake_audio_engine.dart';

void main() {
  group('AppSettings 模型与 SharedPreferences 持久化', () {
    test('字幕字号与主题模式序列化和默认值正确', () {
      expect(SubtitleFontSize.fromStorageKey('small'), SubtitleFontSize.small);
      expect(SubtitleFontSize.fromStorageKey('large'), SubtitleFontSize.large);
      expect(
        SubtitleFontSize.fromStorageKey('unknown'),
        SubtitleFontSize.medium,
      );
      expect(
        SubtitleFontSize.small.scaleFactor,
        lessThan(SubtitleFontSize.medium.scaleFactor),
      );
      expect(
        SubtitleFontSize.large.scaleFactor,
        greaterThan(SubtitleFontSize.medium.scaleFactor),
      );

      expect(themeModeFromStorageKey('light'), ThemeMode.light);
      expect(themeModeFromStorageKey('dark'), ThemeMode.dark);
      expect(themeModeFromStorageKey('system'), ThemeMode.system);
      expect(themeModeFromStorageKey(null), ThemeMode.system);
      expect(themeModeToStorageKey(ThemeMode.dark), 'dark');
    });

    test('SharedPreferencesAppSettingsStorage 完整保存并跨实例恢复', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = SharedPreferencesAppSettingsStorage(prefs);

      expect(storage.loadSync(), const AppSettings());

      await storage.saveDefaultSpeed(1.5);
      await storage.saveDefaultSubtitleMode(SubtitleDisplayMode.englishOnly);
      await storage.saveSubtitleFontSize(SubtitleFontSize.large);
      await storage.saveThemeMode(ThemeMode.dark);

      final reloaded = SharedPreferencesAppSettingsStorage(prefs).loadSync();
      expect(reloaded.defaultSpeed, 1.5);
      expect(reloaded.defaultSubtitleMode, SubtitleDisplayMode.englishOnly);
      expect(reloaded.subtitleFontSize, SubtitleFontSize.large);
      expect(reloaded.themeMode, ThemeMode.dark);

      // 与 PlaybackStorage 共用键，播放器可读取相同默认倍速与字幕模式。
      final playbackStorage = SharedPreferencesPlaybackStorage(prefs);
      expect(await playbackStorage.loadSpeed(), 1.5);
      expect(
        await playbackStorage.loadSubtitleMode(),
        SubtitleDisplayMode.englishOnly,
      );
    });

    test('AppSettingsController 变更偏好同步至播放器与存储', () async {
      final engine = FakeAudioEngine();
      final playbackStorage = InMemoryPlaybackStorage();
      final settingsStorage = InMemoryAppSettingsStorage();

      final container = ProviderContainer(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(playbackStorage),
          appSettingsStorageProvider.overrideWithValue(settingsStorage),
        ],
      );
      addTearDown(container.dispose);

      final ctl = container.read(appSettingsProvider.notifier);
      await ctl.setDefaultSpeed(1.25);
      await ctl.setDefaultSubtitleMode(SubtitleDisplayMode.chineseOnly);
      await ctl.setSubtitleFontSize(SubtitleFontSize.small);
      await ctl.setThemeMode(ThemeMode.light);

      final settings = container.read(appSettingsProvider);
      expect(settings.defaultSpeed, 1.25);
      expect(settings.defaultSubtitleMode, SubtitleDisplayMode.chineseOnly);
      expect(settings.subtitleFontSize, SubtitleFontSize.small);
      expect(settings.themeMode, ThemeMode.light);

      expect(await playbackStorage.loadSpeed(), 1.25);
      expect(
        await playbackStorage.loadSubtitleMode(),
        SubtitleDisplayMode.chineseOnly,
      );
      expect(container.read(playerControllerProvider).speed, 1.25);
      expect(
        container.read(playerControllerProvider).subtitleMode,
        SubtitleDisplayMode.chineseOnly,
      );
    });
  });

  group('StorageUsage 存储统计与格式化', () {
    test('formatStorageSize 正确格式化 B / KB / MB / GB', () {
      expect(formatStorageSize(0), '0 B');
      expect(formatStorageSize(-5), '0 B');
      expect(formatStorageSize(512), '512 B');
      expect(formatStorageSize(1536), '1.5 KB');
      expect(formatStorageSize(2 * 1024 * 1024), '2.0 MB');
      expect(formatStorageSize(3 * 1024 * 1024 * 1024), '3.00 GB');
    });

    test('calculateMediaStorageUsage 准确递归统计 media 目录', () async {
      final tempDir = Directory.systemTemp.createTempSync('heartrace_storage_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      // 无 media 目录时返回空统计
      expect(
        await calculateMediaStorageUsage(tempDir),
        StorageUsageSummary.empty,
      );

      final sub1 = Directory(p.join(tempDir.path, 'media', '100'))
        ..createSync(recursive: true);
      final sub2 = Directory(p.join(tempDir.path, 'media', '200'))
        ..createSync(recursive: true);
      File(p.join(sub1.path, 'audio.mp3'))
          .writeAsBytesSync(List.filled(600, 1));
      File(p.join(sub2.path, 'audio.wav'))
          .writeAsBytesSync(List.filled(424, 2));

      final usage = await calculateMediaStorageUsage(tempDir);
      expect(usage.fileCount, 2);
      expect(usage.totalBytes, 1024);
    });
  });
}
