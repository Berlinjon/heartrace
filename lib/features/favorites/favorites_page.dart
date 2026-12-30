import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/audio/audio_models.dart';
import '../../core/database/app_database.dart';
import '../library/library_providers.dart';
import '../player/player_page.dart';
import '../player/player_providers.dart';
import 'favorite_utils.dart';
import 'favorites_providers.dart';

/// 收藏页原地切片播放器抽象（默认使用 `just_audio`，测试可注入替身）。
abstract class FavoriteClipPlayer {
  Future<void> playClip({
    required String filePath,
    required Duration start,
    required Duration end,
  });

  Future<void> stop();

  Future<void> dispose();
}

class _JustAudioFavoriteClipPlayer implements FavoriteClipPlayer {
  final ja.AudioPlayer _player = ja.AudioPlayer();

  @override
  Future<void> playClip({
    required String filePath,
    required Duration start,
    required Duration end,
  }) async {
    await _player.stop();
    await _player.setAudioSource(
      ja.ClippingAudioSource(
        child: ja.AudioSource.file(filePath),
        start: start,
        end: end,
      ),
    );
    await _player.play();
    await _player.processingStateStream.firstWhere(
      (s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle,
    );
  }

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// 收藏复习页：支持「难句 / 生词」切换、关键词搜索、原地播放原声切片、删除，以及点击回跳原声带语境播放。
class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key, this.clipPlayer});

  /// 可选注入切片播放器（便于测试或外部复用）。
  final FavoriteClipPlayer? clipPlayer;

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final TextEditingController _searchCtl = TextEditingController();
  String _kind = kFavoriteKindSentence;
  String _query = '';
  FavoriteClipPlayer? _ownedClipPlayer;
  int? _playingFavId;
  int _playToken = 0;

  FavoriteClipPlayer get _clipPlayer =>
      widget.clipPlayer ?? (_ownedClipPlayer ??= _JustAudioFavoriteClipPlayer());

  @override
  void dispose() {
    _searchCtl.dispose();
    if (_ownedClipPlayer != null) {
      unawaited(_ownedClipPlayer!.dispose());
    }
    super.dispose();
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _stopInlineClip() async {
    _playToken++;
    if (_playingFavId != null && mounted) {
      setState(() => _playingFavId = null);
    }
    if (widget.clipPlayer != null || _ownedClipPlayer != null) {
      try {
        await _clipPlayer.stop();
      } catch (_) {}
    }
  }

  Future<void> _toggleInlinePlay(Favorite fav) async {
    if (_playingFavId == fav.id) {
      await _stopInlineClip();
      return;
    }

    final mediaId = fav.mediaId;
    if (mediaId == null) {
      _showToast('原音频已删除，仅可查看文本复习');
      return;
    }

    final token = ++_playToken;
    try {
      final media = await ref.read(databaseProvider).findMedia(mediaId);
      if (!mounted || token != _playToken) return;
      if (media == null) {
        _showToast('原音频已删除，仅可查看文本复习');
        return;
      }

      final docsDir = await ref.read(docsDirProvider.future);
      if (!mounted || token != _playToken) return;
      final fullPath = p.join(docsDir.path, media.audioRelPath);
      if (!File(fullPath).existsSync()) {
        _showToast('原音频已删除，仅可查看文本复习');
        return;
      }

      if (ref.read(playerControllerProvider).playing) {
        await ref.read(playerControllerProvider.notifier).pause();
      }
      if (!mounted || token != _playToken) return;

      final startMs = fav.startMs.clamp(0, 1 << 30);
      final endMs = fav.endMs > startMs ? fav.endMs : startMs + 3000;

      setState(() => _playingFavId = fav.id);
      await _clipPlayer.playClip(
        filePath: fullPath,
        start: Duration(milliseconds: startMs),
        end: Duration(milliseconds: endMs),
      );
    } catch (_) {
      if (mounted && token == _playToken) {
        _showToast('无法试听该条原声切片，请稍后重试');
      }
    } finally {
      if (mounted && token == _playToken && _playingFavId == fav.id) {
        setState(() => _playingFavId = null);
      }
    }
  }

  Future<void> _openInPlayer(Favorite fav) async {
    await _stopInlineClip();
    if (!mounted) return;
    final mediaId = fav.mediaId;
    if (mediaId == null) {
      _showToast('原音频已删除，仅可查看文本复习');
      return;
    }

    try {
      final media = await ref.read(databaseProvider).findMedia(mediaId);
      if (!mounted) return;
      if (media == null) {
        _showToast('原音频已删除，仅可查看文本复习');
        return;
      }

      final docsDir = await ref.read(docsDirProvider.future);
      if (!mounted) return;
      final fullPath = p.join(docsDir.path, media.audioRelPath);
      if (!File(fullPath).existsSync()) {
        _showToast('原音频已删除，仅可查看文本复习');
        return;
      }

      final track = PlaybackTrack(
        mediaId: media.id,
        title: media.title,
        filePath: fullPath,
        cueCount: media.cueCount,
      );
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(
            initialTrack: track,
            initialPosition: Duration(milliseconds: fav.startMs),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _showToast('无法回放该条收藏，请稍后重试');
    }
  }

  Future<void> _deleteFavorite(Favorite fav) async {
    if (_playingFavId == fav.id) {
      await _stopInlineClip();
    }
    try {
      await ref.read(favoritesServiceProvider).remove(fav.id);
      if (!mounted) return;
      _showToast('已删除收藏');
    } catch (_) {
      if (!mounted) return;
      _showToast('删除收藏失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final favoritesAsync = ref.watch(favoritesListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('收藏')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: kFavoriteKindSentence,
                      label: Text('难句'),
                      icon: Icon(Icons.format_quote, size: 18),
                    ),
                    ButtonSegment(
                      value: kFavoriteKindWord,
                      label: Text('生词'),
                      icon: Icon(Icons.bookmark_outline, size: 18),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (selection) =>
                      setState(() => _kind = selection.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtl,
                  decoration: InputDecoration(
                    hintText: '搜索单词、句子或备注',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清空搜索',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtl.clear();
                              setState(() => _query = '');
                            },
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: favoritesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 44,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(height: 12),
                      const Text('收藏读取失败，请重启应用后重试'),
                    ],
                  ),
                ),
              ),
              data: (all) {
                final filtered = filterFavorites(
                  all,
                  kind: _kind,
                  query: _query,
                );
                if (filtered.isEmpty) {
                  return _EmptyFavoritesView(
                    kind: _kind,
                    hasQuery: _query.trim().isNotEmpty,
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final fav = filtered[index];
                    return _FavoriteTile(
                      fav: fav,
                      isPlaying: _playingFavId == fav.id,
                      onPlayClip: fav.mediaId == null
                          ? null
                          : () => unawaited(_toggleInlinePlay(fav)),
                      onTap: () => unawaited(_openInPlayer(fav)),
                      onDelete: () => unawaited(_deleteFavorite(fav)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyFavoritesView extends StatelessWidget {
  const _EmptyFavoritesView({required this.kind, required this.hasQuery});

  final String kind;
  final bool hasQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (hasQuery) {
      return Center(
        child: Text(
          '没有找到匹配的收藏',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }
    final isSentence = kind == kFavoriteKindSentence;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSentence ? Icons.star_outline : Icons.bookmark_outline,
              size: 44,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              isSentence ? '还没有收藏的难句' : '还没有收藏的生词',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              isSentence ? '播放音频时点击字幕旁的星标即可收藏难句' : '播放音频时点击字幕旁的收词按钮或长按字幕即可点选生词',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _FavoriteTile extends StatelessWidget {
  const _FavoriteTile({
    required this.fav,
    required this.isPlaying,
    required this.onTap,
    required this.onDelete,
    this.onPlayClip,
  });

  final Favorite fav;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onPlayClip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isWord = fav.kind == kFavoriteKindWord;
    final isAudioDeleted = fav.mediaId == null;
    final timestamp = formatDuration(Duration(milliseconds: fav.startMs));

    return Material(
      color: isPlaying
          ? colors.primaryContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isWord) ...[
                      Row(
                        children: [
                          Text(
                            fav.word,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (fav.note.trim().isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                fav.note,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (fav.en.trim().isNotEmpty)
                      Text(
                        fav.en,
                        style: isWord
                            ? theme.textTheme.bodyMedium
                            : theme.textTheme.bodyLarge?.copyWith(height: 1.35),
                      ),
                    if (fav.zh.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        fav.zh,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!isWord && fav.note.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '笔记：${fav.note}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isAudioDeleted
                                  ? Icons.music_off_outlined
                                  : Icons.play_circle_outline,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${fav.mediaTitle.isEmpty ? '未知音频' : fav.mediaTitle} · $timestamp',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        if (isAudioDeleted)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '原音频已删除',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onPlayClip != null)
                IconButton(
                  key: ValueKey('fav_play_${fav.id}'),
                  icon: Icon(
                    isPlaying
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_outline,
                    size: 22,
                    color: isPlaying ? colors.primary : colors.onSurfaceVariant,
                  ),
                  tooltip: isPlaying ? '停止试听' : '原地试听原声',
                  onPressed: onPlayClip,
                ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                tooltip: '删除收藏',
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
