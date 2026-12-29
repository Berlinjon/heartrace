import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import 'builtin_materials.dart';
import 'library_providers.dart';

/// 内置分级素材浏览与添加页（CEFR A1–C2）。
class BuiltinMaterialsPage extends ConsumerStatefulWidget {
  const BuiltinMaterialsPage({super.key});

  @override
  ConsumerState<BuiltinMaterialsPage> createState() =>
      _BuiltinMaterialsPageState();
}

class _BuiltinMaterialsPageState extends ConsumerState<BuiltinMaterialsPage> {
  final Set<String> _busyIds = {};
  bool _addingAll = false;

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _installOne(BuiltinMaterial item) async {
    if (_addingAll || _busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    try {
      final service = await ref.read(builtinMaterialsServiceProvider.future);
      await service.install(item);
      _showToast('已添加到资料库');
    } catch (_) {
      _showToast('添加「${item.title}」失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(item.id));
      }
    }
  }

  Future<void> _installAll(List<MediaItem> existing) async {
    if (_addingAll || _busyIds.isNotEmpty) return;
    setState(() => _addingAll = true);
    try {
      final service = await ref.read(builtinMaterialsServiceProvider.future);
      final added = await service.installAll(existing);
      if (added == 0) {
        _showToast('全部内置素材已在资料库中');
      } else {
        _showToast('已添加 $added 篇内置素材');
      }
    } catch (_) {
      _showToast('批量添加失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _addingAll = false);
      }
    }
  }

  Color _badgeBackground(String level, ColorScheme colors) {
    return switch (level) {
      'A1' || 'A2' => colors.primaryContainer,
      'B1' || 'B2' => colors.secondaryContainer,
      _ => colors.tertiaryContainer,
    };
  }

  Color _badgeForeground(String level, ColorScheme colors) {
    return switch (level) {
      'A1' || 'A2' => colors.onPrimaryContainer,
      'B1' || 'B2' => colors.onSecondaryContainer,
      _ => colors.onTertiaryContainer,
    };
  }

  @override
  Widget build(BuildContext context) {
    final existing = ref.watch(mediaListProvider).asData?.value ?? const [];
    final allInstalled = kBuiltinMaterials.every(
      (item) => existing.any((m) => m.audioRelPath.contains(item.pathMarker)),
    );
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('内置素材'),
        actions: [
          TextButton(
            key: const ValueKey('builtin_add_all_btn'),
            onPressed: allInstalled || _addingAll || _busyIds.isNotEmpty
                ? null
                : () => unawaited(_installAll(existing)),
            child: Text(
              allInstalled
                  ? '已全部添加'
                  : _addingAll
                  ? '添加中...'
                  : '全部添加',
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: kBuiltinMaterials.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = kBuiltinMaterials[index];
          final installed = existing.any(
            (m) => m.audioRelPath.contains(item.pathMarker),
          );
          final busy = _addingAll && !installed || _busyIds.contains(item.id);

          return Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _badgeBackground(item.level, colors),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      item.level,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _badgeForeground(item.level, colors),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.summary,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${item.cueCount} 句双语 · 约 ${item.durationSec} 秒',
                          style: textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (installed)
                    FilledButton.tonalIcon(
                      key: ValueKey('builtin_add_${item.id}'),
                      onPressed: null,
                      icon: const Icon(Icons.check, size: 16),
                      label: const Text('已添加'),
                    )
                  else
                    FilledButton.tonal(
                      key: ValueKey('builtin_add_${item.id}'),
                      onPressed: busy
                          ? null
                          : () => unawaited(_installOne(item)),
                      child: busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('添加'),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
