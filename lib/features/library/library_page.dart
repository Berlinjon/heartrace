import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/audio/audio_models.dart';
import '../player/player_page.dart';
import '../player/player_providers.dart';
import 'builtin_materials_page.dart';
import 'import_page.dart';
import 'library_providers.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  bool _loadingSample = false;

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadSampleMaterial() async {
    if (_loadingSample) return;
    setState(() => _loadingSample = true);
    try {
      final service = await ref.read(sampleDataServiceProvider.future);
      await service.installSampleMaterial();
      if (!mounted) return;
      _showToast('已加载示例资料，点击即可开始精听体验');
    } catch (_) {
      if (!mounted) return;
      _showToast('加载示例资料失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _loadingSample = false);
      }
    }
  }

  void _openBuiltinMaterials() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BuiltinMaterialsPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(mediaListProvider);
    final activeMediaId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.mediaId),
    );
    final isPlaying = ref.watch(
      playerControllerProvider.select((s) => s.playing),
    );
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('资料库'),
        actions: [
          IconButton(
            key: const ValueKey('open_builtin_materials_btn'),
            tooltip: '内置素材',
            icon: const Icon(Icons.library_books_outlined),
            onPressed: _openBuiltinMaterials,
          ),
        ],
      ),
      body: media.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 44, color: colors.error),
                const SizedBox(height: 12),
                const Text('资料库读取失败，请重启应用后重试'),
              ],
            ),
          ),
        ),
        data: (items) => items.isEmpty
            ? _EmptyLibraryView(
                loadingSample: _loadingSample,
                onLoadSample: () => unawaited(_loadSampleMaterial()),
                onBrowseBuiltin: _openBuiltinMaterials,
              )
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final m = items[i];
                  final isCurrent = activeMediaId == m.id;
                  return Dismissible(
                    key: ValueKey(m.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: colors.errorContainer,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 24),
                      child: const Icon(Icons.delete),
                    ),
                    confirmDismiss: (_) async =>
                        await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('删除这条资料？'),
                            content: Text('「${m.title}」及其字幕会从本机删除。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('取消'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        ) ??
                        false,
                    onDismissed: (_) async {
                      try {
                        await ref
                            .read(playerControllerProvider.notifier)
                            .handleMediaDeleted(m.id);
                        final service = await ref.read(
                          importServiceProvider.future,
                        );
                        await service.remove(m);
                      } catch (_) {
                        if (context.mounted) {
                          _showToast('删除资料时出现异常，请稍后重试');
                        }
                      }
                    },
                    child: ListTile(
                      leading: Icon(
                        isCurrent && isPlaying
                            ? Icons.graphic_eq
                            : Icons.headphones,
                        color: isCurrent ? colors.primary : null,
                      ),
                      title: Text(
                        m.title,
                        style: isCurrent
                            ? TextStyle(
                                color: colors.primary,
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                      subtitle: Text(
                        m.cueCount == 0 ? '无字幕' : '${m.cueCount} 句字幕',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        try {
                          final docsDir = await ref.read(
                            docsDirProvider.future,
                          );
                          if (!context.mounted) return;
                          final fullPath = p.join(docsDir.path, m.audioRelPath);
                          if (!File(fullPath).existsSync()) {
                            _showToast('音频文件已丢失，可左滑删除后重新导入');
                            return;
                          }
                          final track = PlaybackTrack(
                            mediaId: m.id,
                            title: m.title,
                            filePath: fullPath,
                            cueCount: m.cueCount,
                          );
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlayerPage(initialTrack: track),
                            ),
                          );
                        } catch (_) {
                          if (context.mounted) {
                            _showToast('无法打开该音频，请稍后重试');
                          }
                        }
                      },
                    ),
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('导入'),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const ImportPage())),
      ),
    );
  }
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({
    required this.loadingSample,
    required this.onLoadSample,
    required this.onBrowseBuiltin,
  });

  final bool loadingSample;
  final VoidCallback onLoadSample;
  final VoidCallback onBrowseBuiltin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.headphones_outlined,
              size: 52,
              color: colors.primary.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 14),
            Text(
              '还没有音频，点右下角「导入」添加',
              style: theme.textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '首次使用也可以先加载内置示例资料，或按 A1–C2 难度挑选内置素材，快速体验字幕同步、单句循环、AB 复读、盲听和收藏。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.45,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.tonalIcon(
              key: const ValueKey('load_sample_material_btn'),
              onPressed: loadingSample ? null : onLoadSample,
              icon: loadingSample
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined, size: 18),
              label: Text(loadingSample ? '正在准备示例资料...' : '加载示例资料'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('empty_browse_builtin_btn'),
              onPressed: onBrowseBuiltin,
              icon: const Icon(Icons.library_books_outlined, size: 18),
              label: const Text('浏览内置素材 (A1–C2)'),
            ),
          ],
        ),
      ),
    );
  }
}
