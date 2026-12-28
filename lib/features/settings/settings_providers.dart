import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../../core/audio/audio_models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/storage_usage.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../library/library_providers.dart';
import '../player/player_providers.dart';

/// 应用偏好设置持久化存储 Provider。
/// 真实运行时在 `main.dart` 中覆写为 [SharedPreferencesAppSettingsStorage]。
final appSettingsStorageProvider = Provider<AppSettingsStorage>(
  (ref) => InMemoryAppSettingsStorage(),
);

/// 应用偏好设置控制器：管理默认倍速、默认字幕模式、字幕字号与主题模式。
class AppSettingsController extends Notifier<AppSettings> {
  late AppSettingsStorage _storage;

  @override
  AppSettings build() {
    _storage = ref.watch(appSettingsStorageProvider);
    return _storage.loadSync();
  }

  Future<void> setDefaultSpeed(double speed) async {
    final clamped = clampPlaybackSpeed(speed);
    state = state.copyWith(defaultSpeed: clamped);
    await _storage.saveDefaultSpeed(clamped);
    await ref.read(playerControllerProvider.notifier).setSpeed(clamped);
  }

  Future<void> setDefaultSubtitleMode(SubtitleDisplayMode mode) async {
    state = state.copyWith(defaultSubtitleMode: mode);
    await _storage.saveDefaultSubtitleMode(mode);
    await ref.read(playerControllerProvider.notifier).setSubtitleMode(mode);
  }

  Future<void> setSubtitleFontSize(SubtitleFontSize size) async {
    state = state.copyWith(subtitleFontSize: size);
    await _storage.saveSubtitleFontSize(size);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _storage.saveThemeMode(mode);
  }
}

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );

/// 本地已导入音频占用的存储空间；监听资料库列表以便导入或删除后自动刷新。
final mediaStorageUsageProvider = FutureProvider<StorageUsageSummary>((
  ref,
) async {
  ref.watch(mediaListProvider);
  final docsDir = await ref.watch(docsDirProvider.future);
  return calculateMediaStorageUsage(docsDir);
});
