import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/audio_models.dart';
import '../subtitle/subtitle_sync.dart';

/// 应用版本信息（与 pubspec.yaml 保持同步）。
const String kAppVersion = '1.0.1';
const String kAppBuildNumber = '2';
const String kAppVersionDisplay = '$kAppVersion ($kAppBuildNumber)';

/// 字幕字号档位：小 / 中 / 大。
enum SubtitleFontSize {
  small('small', '小', 0.875),
  medium('medium', '中', 1.0),
  large('large', '大', 1.1875);

  const SubtitleFontSize(this.storageKey, this.label, this.scaleFactor);

  final String storageKey;
  final String label;
  final double scaleFactor;

  static SubtitleFontSize fromStorageKey(String? key) {
    for (final size in values) {
      if (size.storageKey == key) return size;
    }
    return SubtitleFontSize.medium;
  }
}

/// 主题模式存储键与显示标签工具函数。
String themeModeToStorageKey(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'system',
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
};

ThemeMode themeModeFromStorageKey(String? key) => switch (key) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '跟随系统',
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
};

/// 应用偏好设置快照。
class AppSettings {
  const AppSettings({
    this.defaultSpeed = kDefaultPlaybackSpeed,
    this.defaultSubtitleMode = SubtitleDisplayMode.bilingual,
    this.subtitleFontSize = SubtitleFontSize.medium,
    this.themeMode = ThemeMode.system,
  });

  final double defaultSpeed;
  final SubtitleDisplayMode defaultSubtitleMode;
  final SubtitleFontSize subtitleFontSize;
  final ThemeMode themeMode;

  AppSettings copyWith({
    double? defaultSpeed,
    SubtitleDisplayMode? defaultSubtitleMode,
    SubtitleFontSize? subtitleFontSize,
    ThemeMode? themeMode,
  }) {
    return AppSettings(
      defaultSpeed: defaultSpeed ?? this.defaultSpeed,
      defaultSubtitleMode: defaultSubtitleMode ?? this.defaultSubtitleMode,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.defaultSpeed == defaultSpeed &&
      other.defaultSubtitleMode == defaultSubtitleMode &&
      other.subtitleFontSize == subtitleFontSize &&
      other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(
    defaultSpeed,
    defaultSubtitleMode,
    subtitleFontSize,
    themeMode,
  );
}

/// 应用偏好设置持久化接口。
abstract class AppSettingsStorage {
  /// 同步读取已持久化的初始设置（避免主题/字号首帧闪烁）。
  AppSettings loadSync();

  Future<void> saveDefaultSpeed(double speed);

  Future<void> saveDefaultSubtitleMode(SubtitleDisplayMode mode);

  Future<void> saveSubtitleFontSize(SubtitleFontSize size);

  Future<void> saveThemeMode(ThemeMode mode);
}

/// 基于 SharedPreferences 的设置持久化实现。
/// 默认倍速与默认字幕模式与 [SharedPreferencesPlaybackStorage] 共用同一键，保持设置页与播放页一致。
class SharedPreferencesAppSettingsStorage implements AppSettingsStorage {
  SharedPreferencesAppSettingsStorage(this._prefs);

  final SharedPreferences _prefs;

  static const _speedKey = 'playback_speed';
  static const _subtitleModeKey = 'subtitle_display_mode';
  static const _fontSizeKey = 'subtitle_font_size';
  static const _themeModeKey = 'app_theme_mode';

  @override
  AppSettings loadSync() {
    final rawSpeed = _prefs.getDouble(_speedKey);
    return AppSettings(
      defaultSpeed: rawSpeed == null
          ? kDefaultPlaybackSpeed
          : clampPlaybackSpeed(rawSpeed),
      defaultSubtitleMode: SubtitleDisplayMode.fromStorageKey(
        _prefs.getString(_subtitleModeKey),
      ),
      subtitleFontSize: SubtitleFontSize.fromStorageKey(
        _prefs.getString(_fontSizeKey),
      ),
      themeMode: themeModeFromStorageKey(_prefs.getString(_themeModeKey)),
    );
  }

  @override
  Future<void> saveDefaultSpeed(double speed) async {
    await _prefs.setDouble(_speedKey, clampPlaybackSpeed(speed));
  }

  @override
  Future<void> saveDefaultSubtitleMode(SubtitleDisplayMode mode) async {
    await _prefs.setString(_subtitleModeKey, mode.storageKey);
  }

  @override
  Future<void> saveSubtitleFontSize(SubtitleFontSize size) async {
    await _prefs.setString(_fontSizeKey, size.storageKey);
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) async {
    await _prefs.setString(_themeModeKey, themeModeToStorageKey(mode));
  }
}

/// 内存设置存储实现（供单元测试和降级场景使用）。
class InMemoryAppSettingsStorage implements AppSettingsStorage {
  InMemoryAppSettingsStorage([AppSettings initial = const AppSettings()])
    : _current = initial;

  AppSettings _current;

  @override
  AppSettings loadSync() => _current;

  @override
  Future<void> saveDefaultSpeed(double speed) async {
    _current = _current.copyWith(defaultSpeed: clampPlaybackSpeed(speed));
  }

  @override
  Future<void> saveDefaultSubtitleMode(SubtitleDisplayMode mode) async {
    _current = _current.copyWith(defaultSubtitleMode: mode);
  }

  @override
  Future<void> saveSubtitleFontSize(SubtitleFontSize size) async {
    _current = _current.copyWith(subtitleFontSize: size);
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) async {
    _current = _current.copyWith(themeMode: mode);
  }
}
