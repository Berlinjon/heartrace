import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/pronunciation/azure_speech_scorer.dart';
import '../../core/pronunciation/pronunciation_config.dart';
import '../../core/pronunciation/pronunciation_models.dart';
import 'pronunciation_providers.dart';

/// 发音评估 BYOK 设置页：允许用户自带 Azure Speech Key，默认关闭以保持纯离线。
class PronunciationSettingsPage extends ConsumerStatefulWidget {
  const PronunciationSettingsPage({super.key});

  @override
  ConsumerState<PronunciationSettingsPage> createState() =>
      _PronunciationSettingsPageState();
}

class _PronunciationSettingsPageState
    extends ConsumerState<PronunciationSettingsPage> {
  final _keyCtl = TextEditingController();
  final _regionCtl = TextEditingController();
  bool _enabled = false;
  bool _obscureKey = true;
  bool _initialized = false;
  bool _saving = false;
  bool _testing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _keyCtl.dispose();
    _regionCtl.dispose();
    super.dispose();
  }

  void _syncFromConfig(PronunciationConfig config) {
    if (_initialized) return;
    _initialized = true;
    _enabled = config.enabled;
    _keyCtl.text = config.azureKey;
    _regionCtl.text = config.azureRegion;
  }

  PronunciationConfig _draftConfig() => PronunciationConfig(
    enabled: _enabled,
    azureKey: _keyCtl.text.trim(),
    azureRegion: _regionCtl.text.trim().toLowerCase(),
  );

  Future<void> _save() async {
    if (_saving) return;
    final draft = _draftConfig();
    if (draft.enabled && !draft.hasCredentials) {
      setState(() {
        _statusMessage = '开启评分前请先填写 Azure Speech Key 和区域（Region）';
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      await ref.read(pronunciationConfigProvider.notifier).saveConfig(draft);
      if (!mounted) return;
      setState(() {
        _statusMessage = draft.isReady ? '已加密保存配置并开启 AI 发音评估' : '已保存配置（当前为纯离线模式）';
        _statusIsError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = '保存配置失败，请稍后重试';
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    final draft = _draftConfig();
    setState(() {
      _testing = true;
      _statusMessage = null;
    });

    final scorer = AzureSpeechScorer(config: draft);
    try {
      await scorer.verifyConnection();
      if (!mounted) return;
      setState(() {
        _statusMessage = '连接成功：Key 与区域（${draft.normalizedRegion}）验证通过';
        _statusIsError = false;
      });
    } on PronunciationException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = '连通性测试出现异常，请稍后重试';
        _statusIsError = true;
      });
    } finally {
      scorer.dispose();
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _clear() async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('清除发音评估配置？'),
            content: const Text('将从本机安全存储中删除 Azure Key 并切回纯离线模式。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('清除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    await ref.read(pronunciationConfigProvider.notifier).clearConfig();
    if (!mounted) return;
    setState(() {
      _enabled = false;
      _keyCtl.clear();
      _regionCtl.text = 'eastus';
      _statusMessage = '已清除配置，恢复纯离线模式';
      _statusIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(pronunciationConfigProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('发音评估（可选）')),
      body: configAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('读取配置失败，请重启应用后重试')),
        data: (config) {
          _syncFromConfig(config);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  '未开启时，跟读录音与「原声 / 我的录音」对比仍完全离线可用。'
                  '开启后，仅当您主动点击评分时，当前跟读录音片段才会直连发送至您配置的 Azure Speech 服务，不经过听迹服务器。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                key: const ValueKey('pronunciation_enable_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('启用 AI 发音评估（BYOK）'),
                subtitle: const Text('使用您自己的 Azure Speech 资源进行词级/音素级评分'),
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('pronunciation_key_field'),
                controller: _keyCtl,
                obscureText: _obscureKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Azure Speech Subscription Key',
                  hintText: '粘贴您的 Key（仅加密存于本机）',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _obscureKey ? '显示 Key' : '隐藏 Key',
                    icon: Icon(
                      _obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    ),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('pronunciation_region_field'),
                controller: _regionCtl,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: '服务区域（Region）',
                  hintText: '例如 eastus / westus / eastasia',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final region in kCommonAzureSpeechRegions)
                    ChoiceChip(
                      label: Text(region),
                      selected: _regionCtl.text.trim().toLowerCase() == region,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        _regionCtl.text = region;
                      }),
                    ),
                ],
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _statusIsError
                        ? colors.errorContainer
                        : colors.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _statusIsError
                          ? colors.onErrorContainer
                          : colors.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('pronunciation_test_btn'),
                      onPressed: _testing || _saving
                          ? null
                          : () => unawaited(_testConnection()),
                      child: Text(_testing ? '测试中...' : '测试连接'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('pronunciation_save_btn'),
                      onPressed: _saving || _testing
                          ? null
                          : () => unawaited(_save()),
                      child: Text(_saving ? '保存中...' : '保存配置'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('pronunciation_clear_btn'),
                onPressed: _saving || _testing ? null : () => unawaited(_clear()),
                child: const Text('清除已保存的 Key'),
              ),
            ],
          );
        },
      ),
    );
  }
}
