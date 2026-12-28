import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/audio/audio_models.dart';
import '../player/player_page.dart';
import '../player/player_providers.dart';
import 'import_page.dart';
import 'library_providers.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(mediaListProvider);
    final activeMediaId = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack?.mediaId),
    );
    final isPlaying = ref.watch(
      playerControllerProvider.select((s) => s.playing),
    );
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('资料库')),
      body: media.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('读取失败：$e')),
        data: (items) => items.isEmpty
            ? const Center(child: Text('还没有音频，点右下角「导入」添加'))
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
                      await ref
                          .read(playerControllerProvider.notifier)
                          .handleMediaDeleted(m.id);
                      final service = await ref.read(
                        importServiceProvider.future,
                      );
                      await service.remove(m);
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
                        final docsDir = await ref.read(docsDirProvider.future);
                        if (!context.mounted) return;
                        final track = PlaybackTrack(
                          mediaId: m.id,
                          title: m.title,
                          filePath: p.join(docsDir.path, m.audioRelPath),
                          cueCount: m.cueCount,
                        );
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PlayerPage(initialTrack: track),
                          ),
                        );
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
