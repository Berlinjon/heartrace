import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_page.dart';
import 'library_providers.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(mediaListProvider);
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
                  return Dismissible(
                    key: ValueKey(m.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: Theme.of(context).colorScheme.errorContainer,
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
                      final service = await ref.read(
                        importServiceProvider.future,
                      );
                      await service.remove(m);
                    },
                    child: ListTile(
                      leading: const Icon(Icons.headphones),
                      title: Text(m.title),
                      subtitle: Text(
                        m.cueCount == 0 ? '无字幕' : '${m.cueCount} 句字幕',
                      ),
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
