import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/storage_usage.dart';
import '../../core/subtitle/subtitle_sync.dart';
import 'licenses_page.dart';
import 'privacy_policy_page.dart';
import 'settings_providers.dart';

/// 设置页面：偏好设置（默认倍速、默认字幕模式、字幕字号、主题模式）、存储管理与关于合规。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final ctl = ref.read(appSettingsProvider.notifier);
    final storageAsync = ref.watch(mediaStorageUsageProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _SectionHeader(title: '偏好设置'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('默认播放倍速', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final preset in kPlaybackSpeedPresets)
                      ChoiceChip(
                        key: ValueKey('settings_speed_$preset'),
                        label: Text(formatSpeed(preset)),
                        selected: (settings.defaultSpeed - preset).abs() < 0.01,
                        onSelected: (_) =>
                            unawaited(ctl.setDefaultSpeed(preset)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('默认字幕显示模式', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final mode in SubtitleDisplayMode.values)
                      ChoiceChip(
                        key: ValueKey('settings_sub_${mode.storageKey}'),
                        label: Text(mode.label),
                        selected: settings.defaultSubtitleMode == mode,
                        onSelected: (_) =>
                            unawaited(ctl.setDefaultSubtitleMode(mode)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text('字幕字号', style: theme.textTheme.titleSmall),
                    const SizedBox(width: 8),
                    Text(
                      '当前：${settings.subtitleFontSize.label}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<SubtitleFontSize>(
                    key: const ValueKey('settings_font_size'),
                    showSelectedIcon: false,
                    segments: [
                      for (final size in SubtitleFontSize.values)
                        ButtonSegment(value: size, label: Text(size.label)),
                    ],
                    selected: {settings.subtitleFontSize},
                    onSelectionChanged: (selection) =>
                        unawaited(ctl.setSubtitleFontSize(selection.first)),
                  ),
                ),
                const SizedBox(height: 16),
                Text('主题模式', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    key: const ValueKey('settings_theme_mode'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('跟随系统'),
                      ),
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (selection) =>
                        unawaited(ctl.setThemeMode(selection.first)),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          const _SectionHeader(title: '存储管理'),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('已导入音频占用空间'),
            subtitle: storageAsync.when(
              loading: () => const Text('正在统计...'),
              error: (_, _) => const Text('暂无法统计本地空间'),
              data: (usage) => Text(
                usage.fileCount == 0
                    ? '0 B（暂无已导入音频）'
                    : '${formatStorageSize(usage.totalBytes)}（${usage.fileCount} 个文件）',
              ),
            ),
            trailing: IconButton(
              tooltip: '重新统计',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(mediaStorageUsageProvider),
            ),
          ),
          const Divider(height: 1),
          const _SectionHeader(title: '关于与合规'),
          const ListTile(
            leading: Icon(Icons.headphones_outlined),
            title: Text('听迹 · HearTrace'),
            subtitle: Text('纯本地离线英语精听工具 · heartrace.app'),
            trailing: Text('v$kAppVersionDisplay'),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('隐私政策'),
            subtitle: const Text('纯本地离线运行，不上传任何音频与个人数据'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PrivacyPolicyPage(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('开源组件许可证'),
            subtitle: const Text('查看依赖清单与开源协议'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LicensesPage()),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
