import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/audio/audio_models.dart';
import '../../core/database/app_database.dart';
import '../../core/review/review_schedule_service.dart';
import '../../core/stats/study_stats.dart';
import '../favorites/favorites_providers.dart';
import '../player/player_page.dart';
import '../player/player_providers.dart';
import '../review/review_providers.dart';
import '../stats/study_stats_providers.dart';
import 'builtin_materials_page.dart';
import 'import_page.dart';
import 'library_providers.dart';

/// 资料库顶部轻分类筛选。
enum LibraryFilter {
  all('全部'),
  builtin('内置'),
  imported('导入'),
  recent('最近播放');

  const LibraryFilter(this.label);

  final String label;
}

/// 判断一条资料是否属于内置/示例素材。
bool isBuiltinLibraryItem(MediaItem item) =>
    item.audioRelPath.contains('builtin_') ||
    item.audioRelPath.contains('sample_');

/// 按筛选标签与搜索关键词过滤资料列表；「最近播放」按最近播放时间倒序排列。
List<MediaItem> filterLibraryItems(
  List<MediaItem> items,
  LibraryFilter filter,
  Map<int, int> lastPlayedMs, {
  String query = '',
}) {
  final byFilter = switch (filter) {
    LibraryFilter.all => items,
    LibraryFilter.builtin => items.where(isBuiltinLibraryItem).toList(),
    LibraryFilter.imported =>
      items.where((m) => !isBuiltinLibraryItem(m)).toList(),
    LibraryFilter.recent =>
      items.where((m) => (lastPlayedMs[m.id] ?? 0) > 0).toList()..sort(
        (a, b) => (lastPlayedMs[b.id] ?? 0).compareTo(lastPlayedMs[a.id] ?? 0),
      ),
  };
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return byFilter;
  return byFilter
      .where((m) => m.title.toLowerCase().contains(needle))
      .toList();
}

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _searchCtl = TextEditingController();
  bool _loadingSample = false;
  LibraryFilter _filter = LibraryFilter.all;
  String _query = '';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openMediaItem(MediaItem m) async {
    try {
      final docsDir = await ref.read(docsDirProvider.future);
      if (!mounted) return;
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
        MaterialPageRoute<void>(builder: (_) => PlayerPage(initialTrack: track)),
      );
    } catch (_) {
      if (mounted) {
        _showToast('无法打开该音频，请稍后重试');
      }
    }
  }

  Future<void> _markReviewed(DueReviewItem item) async {
    try {
      final nextDays = await ref
          .read(reviewScheduleServiceProvider)
          .markReviewed(
            mediaId: item.media.id,
            currentStage: item.schedule.stage,
          );
      if (!mounted) return;
      _showToast('已完成本轮复习，下次提醒在 $nextDays 天后');
    } catch (_) {
      if (!mounted) return;
      _showToast('更新复习进度失败，请稍后重试');
    }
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
    final stats = ref.watch(studyStatsProvider);
    final favoritesCount =
        ref.watch(favoritesListProvider).asData?.value.length ?? 0;
    final lastPlayedMs =
        ref.watch(recentPlayedTimestampsProvider).asData?.value ??
        const <int, int>{};
    final progressByMedia =
        ref.watch(mediaPlaybackProgressProvider).asData?.value ??
        const <int, MediaPlaybackProgress>{};
    final dueReviews = ref.watch(dueReviewItemsProvider);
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
        data: (items) {
          if (items.isEmpty) {
            return _EmptyLibraryView(
              loadingSample: _loadingSample,
              onLoadSample: () => unawaited(_loadSampleMaterial()),
              onBrowseBuiltin: _openBuiltinMaterials,
            );
          }
          final filtered = filterLibraryItems(
            items,
            _filter,
            lastPlayedMs,
            query: _query,
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: _StudyStatsCard(
                  stats: stats,
                  favoritesCount: favoritesCount,
                ),
              ),
              if (dueReviews.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: _DueReviewCard(
                    items: dueReviews,
                    onOpen: (item) => unawaited(_openMediaItem(item.media)),
                    onMarkReviewed: (item) => unawaited(_markReviewed(item)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: TextField(
                  key: const ValueKey('library_search_field'),
                  controller: _searchCtl,
                  decoration: InputDecoration(
                    hintText: '搜索资料标题',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清空搜索',
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtl.clear();
                              setState(() => _query = '');
                            },
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final f in LibraryFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: ValueKey('library_filter_${f.name}'),
                          label: Text(f.label),
                          selected: _filter == f,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          _query.trim().isNotEmpty
                              ? '没有找到匹配的资料'
                              : (_filter == LibraryFilter.recent
                                    ? '还没有最近播放记录'
                                    : '当前分类下暂无音频'),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final m = filtered[i];
                          final isCurrent = activeMediaId == m.id;
                          final progress = progressByMedia[m.id];
                          final fraction = progress?.fraction;
                          final posLabel =
                              progress != null && progress.positionMs > 0
                              ? (progress.durationMs > 0
                                    ? '${formatDuration(Duration(milliseconds: progress.positionMs))} / ${formatDuration(Duration(milliseconds: progress.durationMs))}'
                                    : '已听 ${formatDuration(Duration(milliseconds: progress.positionMs))}')
                              : null;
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
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('取消'),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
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
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    posLabel == null
                                        ? (m.cueCount == 0
                                              ? '无字幕'
                                              : '${m.cueCount} 句字幕')
                                        : '${m.cueCount == 0 ? '无字幕' : '${m.cueCount} 句字幕'} · $posLabel',
                                  ),
                                  if (fraction != null) ...[
                                    const SizedBox(height: 5),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(2),
                                      child: LinearProgressIndicator(
                                        key: ValueKey(
                                          'library_progress_${m.id}',
                                        ),
                                        value: fraction,
                                        minHeight: 3,
                                        backgroundColor:
                                            colors.surfaceContainerHighest,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => unawaited(_openMediaItem(m)),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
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

class _DueReviewCard extends StatelessWidget {
  const _DueReviewCard({
    required this.items,
    required this.onOpen,
    required this.onMarkReviewed,
  });

  final List<DueReviewItem> items;
  final ValueChanged<DueReviewItem> onOpen;
  final ValueChanged<DueReviewItem> onMarkReviewed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visible = items.take(3).toList(growable: false);

    return Container(
      key: const ValueKey('due_review_card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.history_edu_outlined, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Text(
                '今日待复习（${items.length}）',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '1→3→7→14天',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final item in visible)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => onOpen(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.media.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.schedule.lastScore != null
                                  ? '${reviewStageLabel(item.schedule.stage)} · 上次评分 ${item.schedule.lastScore!.round()}'
                                  : reviewStageLabel(item.schedule.stage),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: ValueKey('mark_reviewed_${item.media.id}'),
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => onMarkReviewed(item),
                    child: const Text('已复习'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StudyStatsCard extends StatelessWidget {
  const _StudyStatsCard({required this.stats, required this.favoritesCount});

  final StudyStats stats;
  final int favoritesCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final todayLabel = formatStudyDuration(stats.effectiveTodaySeconds());
    final streak = stats.effectiveStreakDays();

    return Container(
      key: const ValueKey('study_stats_card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StatCell(
              label: '今日已听',
              value: todayLabel,
              colors: colors,
              theme: theme,
            ),
          ),
          Container(
            width: 1,
            height: 24,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          Expanded(
            child: _StatCell(
              label: '连续练习',
              value: '$streak 天',
              colors: colors,
              theme: theme,
            ),
          ),
          Container(
            width: 1,
            height: 24,
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
          Expanded(
            child: _StatCell(
              label: '累计收藏',
              value: '$favoritesCount 条',
              colors: colors,
              theme: theme,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    required this.colors,
    required this.theme,
  });

  final String label;
  final String value;
  final ColorScheme colors;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.primary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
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
