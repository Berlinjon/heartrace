import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/storage_usage.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../../core/update/app_update_service.dart';
import 'licenses_page.dart';
import 'privacy_policy_page.dart';
import 'pronunciation_providers.dart';
import 'pronunciation_settings_page.dart';
import 'settings_providers.dart';

/// 设置页面：偏好设置（默认倍速、默认字幕模式、字幕字号、主题模式）、存储管理与关于合规。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final ctl = ref.read(appSettingsProvider.notifier);
    final storageAsync = ref.watch(mediaStorageUsageProvider);
    final pronConfig = ref.watch(pronunciationConfigProvider).asData?.value;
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
          const _SectionHeader(title: '跟读与评分'),
          ListTile(
            key: const ValueKey('settings_pronunciation_entry'),
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const Text('AI 发音评估（可选 · BYOK）'),
            subtitle: Text(
              pronConfig != null && pronConfig.isReady
                  ? '已开启 · Azure Speech (${pronConfig.normalizedRegion})'
                  : '未开启（默认纯离线，可随时自带 Key 开启）',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PronunciationSettingsPage(),
              ),
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings_online_dictionary_switch'),
            secondary: const Icon(Icons.menu_book_outlined),
            title: const Text('点词查词联网增强（可选）'),
            subtitle: const Text('离线高频词库未命中时，自动查询免费开放词典'),
            value: settings.onlineDictionaryEnabled,
            onChanged: (v) => unawaited(ctl.setOnlineDictionaryEnabled(v)),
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
          const _CheckUpdateTile(),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('隐私政策'),
            subtitle: const Text('默认纯本地离线；可选 BYOK 发音评估直连说明'),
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

class _CheckUpdateTile extends ConsumerStatefulWidget {
  const _CheckUpdateTile();

  @override
  ConsumerState<_CheckUpdateTile> createState() => _CheckUpdateTileState();
}

class _CheckUpdateTileState extends ConsumerState<_CheckUpdateTile> {
  bool _checking = false;

  Future<void> _checkForUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    late final AppUpdateCheckResult result;
    try {
      result = await ref.read(appUpdateServiceProvider).checkForUpdate();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    switch (result) {
      case AppUpdateUpToDate(:final currentVersion):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('当前已是最新版本（v$currentVersion）')));
      case AppUpdateAvailable():
        await _showUpdateAvailableDialog(result);
      case AppUpdateError():
        await _showUpdateErrorDialog(result);
    }
  }

  Future<void> _showUpdateAvailableDialog(AppUpdateAvailable result) async {
    final notes = result.releaseNotes.trim().isEmpty
        ? '本次更新未提供详细说明，可前往发布页查看。'
        : result.releaseNotes.trim();
    final shouldDownload = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('发现新版本'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('最新版本：v${result.latestVersion}'),
                const SizedBox(height: 12),
                Text(notes),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('settings_check_update_later'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('稍后再说'),
            ),
            FilledButton(
              key: const ValueKey('settings_check_update_download'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('下载新版本'),
            ),
          ],
        );
      },
    );
    if (shouldDownload == true && mounted) {
      await _openUrl(result.downloadUrl, fallbackMessage: '无法打开下载链接，请稍后重试');
    }
  }

  Future<void> _showUpdateErrorDialog(AppUpdateError result) async {
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('检查更新失败'),
          content: Text(result.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('关闭'),
            ),
            FilledButton(
              key: const ValueKey('settings_check_update_open_releases'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('打开发布页'),
            ),
          ],
        );
      },
    );
    if (shouldOpen == true && mounted) {
      await _openUrl(result.releasesUrl, fallbackMessage: '无法打开发布页，请稍后重试');
    }
  }

  Future<void> _openUrl(String url, {required String fallbackMessage}) async {
    final uri = Uri.tryParse(url);
    var launched = false;
    if (uri != null) {
      try {
        launched = await ref.read(externalUrlLauncherProvider)(uri);
      } catch (_) {
        launched = false;
      }
    }
    if (!launched && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(fallbackMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: const ValueKey('settings_check_update'),
      leading: const Icon(Icons.system_update_outlined),
      title: const Text('检查更新'),
      subtitle: const Text('当前版本 v$kAppVersion'),
      trailing: _checking
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('v$kAppVersion'),
      enabled: !_checking,
      onTap: _checking ? null : () => unawaited(_checkForUpdate()),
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
