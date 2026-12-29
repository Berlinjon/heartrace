import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings/app_settings.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../favorites/favorite_utils.dart';
import '../settings/settings_providers.dart';
import 'player_providers.dart';

/// 字幕同步列表：
/// - 订阅 M2 的实时进度流，用二分查找定位当前句并自动滚动至视口舒适区域；
/// - 用户手动上下滑动时自动暂停跟随（不与用户抢屏幕），并浮出「回到当前句」按钮；
/// - 点击任意一句立即跳转播放并恢复自动跟随；
/// - 支持行内星标收藏/取消难句，以及点击收词按钮或长按字幕点选单词收藏生词。
class SubtitleSyncView extends ConsumerStatefulWidget {
  const SubtitleSyncView({
    super.key,
    required this.cues,
    required this.mode,
    required this.onCueTap,
    this.subtitleOffsetMs = 0,
    this.hideChineseSpoiler = false,
    this.favoritedStartMs = const {},
    this.onToggleSentenceFavorite,
    this.onCollectWord,
  });

  final List<TimedSubtitle> cues;
  final SubtitleDisplayMode mode;
  final ValueChanged<TimedSubtitle> onCueTap;
  final int subtitleOffsetMs;
  final bool hideChineseSpoiler;
  final Set<int> favoritedStartMs;
  final ValueChanged<TimedSubtitle>? onToggleSentenceFavorite;
  final ValueChanged<TimedSubtitle>? onCollectWord;

  @override
  ConsumerState<SubtitleSyncView> createState() => _SubtitleSyncViewState();
}

class _SubtitleSyncViewState extends ConsumerState<SubtitleSyncView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};
  final Map<int, double> _itemHeights = {};
  final Set<int> _revealedCueIndices = {};

  bool _autoFollow = true;
  int _lastActiveIndex = -1;
  int _programmaticScrollDepth = 0;
  SubtitleFontSize? _lastFontSize;

  @override
  void didUpdateWidget(covariant SubtitleSyncView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cues, widget.cues)) {
      _itemKeys.clear();
      _itemHeights.clear();
      _revealedCueIndices.clear();
      _autoFollow = true;
      _lastActiveIndex = -1;
    } else if (oldWidget.mode != widget.mode ||
        oldWidget.hideChineseSpoiler != widget.hideChineseSpoiler) {
      // 切换双语/单语或防剧透状态会改变每行高度，清空高度缓存以便下次估算更准确。
      _itemHeights.clear();
      if (!widget.hideChineseSpoiler) {
        _revealedCueIndices.clear();
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _itemKeys.putIfAbsent(index, () => GlobalKey(debugLabel: 'cue_$index'));

  double _estimatedItemHeight() {
    if (_itemHeights.isNotEmpty) {
      final sum = _itemHeights.values.fold<double>(0, (a, b) => a + b);
      return sum / _itemHeights.length;
    }
    return widget.mode == SubtitleDisplayMode.bilingual ? 84.0 : 54.0;
  }

  void _recordRenderedHeight(int index) {
    final ctx = _itemKeys[index]?.currentContext;
    final height = ctx?.size?.height;
    if (height != null && height > 0) {
      _itemHeights[index] = height;
    }
  }

  Future<void> _scrollToIndex(int index) async {
    if (!mounted || index < 0 || index >= widget.cues.length) return;
    if (!_scrollController.hasClients) return;

    _programmaticScrollDepth++;
    try {
      final mountedCtx = _itemKeys[index]?.currentContext;
      if (mountedCtx != null && mountedCtx.mounted) {
        _recordRenderedHeight(index);
        await Scrollable.ensureVisible(
          mountedCtx,
          alignment: 0.32,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
        return;
      }

      // 目标句尚未挂载在可视窗口内时，先按已测/估算高度跳到附近再精确定位。
      final fallbackHeight = _estimatedItemHeight();
      var estimatedOffset = 0.0;
      for (var i = 0; i < index; i++) {
        estimatedOffset += _itemHeights[i] ?? fallbackHeight;
      }
      final position = _scrollController.position;
      final targetOffset = (estimatedOffset - position.viewportDimension * 0.32)
          .clamp(0.0, position.maxScrollExtent);
      _scrollController.jumpTo(targetOffset);

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final refinedCtx = _itemKeys[index]?.currentContext;
      if (refinedCtx != null && refinedCtx.mounted) {
        _recordRenderedHeight(index);
        await Scrollable.ensureVisible(
          refinedCtx,
          alignment: 0.32,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _programmaticScrollDepth--;
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    final isUserDragStart =
        notification is ScrollStartNotification &&
        notification.dragDetails != null;
    final isUserWheelOrFling =
        notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle &&
        _programmaticScrollDepth == 0;

    if ((isUserDragStart || isUserWheelOrFling) && _autoFollow) {
      setState(() => _autoFollow = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = ref.watch(
      appSettingsProvider.select((s) => s.subtitleFontSize),
    );
    if (_lastFontSize != null && _lastFontSize != fontSize) {
      _itemHeights.clear();
    }
    _lastFontSize = fontSize;

    final streamPos = ref.watch(playbackPositionStreamProvider).asData?.value;
    final fallbackPos = ref.watch(
      playerControllerProvider.select((s) => s.position),
    );
    final effectivePos = streamPos ?? fallbackPos;
    final effectivePositionMs =
        effectivePos.inMilliseconds - widget.subtitleOffsetMs;
    final activeIndex = findActiveCueIndex(widget.cues, effectivePositionMs);

    if (activeIndex != _lastActiveIndex) {
      _lastActiveIndex = activeIndex;
      if (_autoFollow && activeIndex >= 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _autoFollow) {
            unawaited(_scrollToIndex(activeIndex));
          }
        });
      }
    }

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 72),
            itemCount: widget.cues.length,
            itemBuilder: (context, index) {
              final cue = widget.cues[index];
              final isActive = index == activeIndex;
              final isFavorited = widget.favoritedStartMs.contains(cue.startMs);
              final hasEnglishWords = extractEnglishWords(cue.en).isNotEmpty;
              final spoilerEnabled =
                  widget.hideChineseSpoiler &&
                  widget.mode == SubtitleDisplayMode.bilingual;
              final isChineseHidden =
                  spoilerEnabled && !_revealedCueIndices.contains(cue.idx);
              return KeyedSubtree(
                key: _keyFor(index),
                child: _SubtitleCueTile(
                  cue: cue,
                  mode: widget.mode,
                  fontScale: fontSize.scaleFactor,
                  isActive: isActive,
                  positionMs: effectivePositionMs,
                  isChineseHidden: isChineseHidden,
                  onToggleRevealChinese: spoilerEnabled
                      ? () {
                          setState(() {
                            if (!_revealedCueIndices.add(cue.idx)) {
                              _revealedCueIndices.remove(cue.idx);
                            }
                          });
                        }
                      : null,
                  isFavorited: isFavorited,
                  onTap: () {
                    if (!_autoFollow) {
                      setState(() => _autoFollow = true);
                    }
                    widget.onCueTap(cue);
                  },
                  onToggleFavorite: widget.onToggleSentenceFavorite == null
                      ? null
                      : () => widget.onToggleSentenceFavorite!(cue),
                  onCollectWord:
                      widget.onCollectWord == null || !hasEnglishWords
                      ? null
                      : () => widget.onCollectWord!(cue),
                ),
              );
            },
          ),
        ),
        if (!_autoFollow && activeIndex >= 0)
          Positioned(
            right: 16,
            bottom: 12,
            child: FilledButton.tonalIcon(
              onPressed: () {
                setState(() => _autoFollow = true);
                unawaited(_scrollToIndex(activeIndex));
              },
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('回到当前句'),
            ),
          ),
      ],
    );
  }
}

class _SubtitleCueTile extends StatelessWidget {
  const _SubtitleCueTile({
    required this.cue,
    required this.mode,
    required this.fontScale,
    required this.isActive,
    required this.positionMs,
    required this.isChineseHidden,
    required this.isFavorited,
    required this.onTap,
    this.onToggleRevealChinese,
    this.onToggleFavorite,
    this.onCollectWord,
  });

  final TimedSubtitle cue;
  final SubtitleDisplayMode mode;
  final double fontScale;
  final bool isActive;
  final int positionMs;
  final bool isChineseHidden;
  final bool isFavorited;
  final VoidCallback onTap;
  final VoidCallback? onToggleRevealChinese;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onCollectWord;

  Widget _buildEnglishText({
    required String enText,
    required TextStyle? baseStyle,
    required ColorScheme colors,
  }) {
    if (enText.isEmpty) {
      return Text('（本句无英文字幕）', style: baseStyle);
    }
    if (!isActive) {
      return Text(enText, style: baseStyle);
    }
    final activeWordIdx = findActiveWordIndex(cue, positionMs);
    if (activeWordIdx < 0) {
      return Text(enText, style: baseStyle);
    }
    final tokens = tokenizeSubtitleLine(enText);
    var wordCursor = 0;
    return Text.rich(
      TextSpan(
        children: [
          for (final token in tokens)
            if (!token.isWord)
              TextSpan(text: token.text)
            else
              () {
                final idx = wordCursor++;
                if (idx == activeWordIdx) {
                  return TextSpan(
                    text: token.text,
                    style: TextStyle(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                      backgroundColor: colors.primary.withValues(alpha: 0.18),
                    ),
                  );
                }
                if (idx < activeWordIdx) {
                  return TextSpan(
                    text: token.text,
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                }
                return TextSpan(
                  text: token.text,
                  style: TextStyle(
                    color: colors.onPrimaryContainer.withValues(alpha: 0.58),
                    fontWeight: FontWeight.w500,
                  ),
                );
              }(),
        ],
      ),
      style: baseStyle,
    );
  }

  Widget _buildChineseArea({
    required String zhText,
    required TextStyle? zhStyle,
    required ColorScheme colors,
    required ThemeData theme,
  }) {
    if (isChineseHidden && zhText.isNotEmpty) {
      return InkWell(
        key: ValueKey('reveal_zh_${cue.idx}'),
        borderRadius: BorderRadius.circular(8),
        onTap: onToggleRevealChinese,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.visibility_outlined,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                '点击显示译文',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final textWidget = Text(
      zhText.isNotEmpty ? zhText : '（本句无中文字幕）',
      style: zhStyle,
    );
    if (onToggleRevealChinese != null && zhText.isNotEmpty) {
      return GestureDetector(
        key: ValueKey('hide_zh_${cue.idx}'),
        behavior: HitTestBehavior.opaque,
        onTap: onToggleRevealChinese,
        child: textWidget,
      );
    }
    return textWidget;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showEn = mode.showsEnglish;
    final showZh = mode.showsChinese;

    final enText = cue.en.trim();
    final zhText = cue.zh.trim();
    final baseEnSize = theme.textTheme.bodyLarge?.fontSize ?? 16.0;
    final baseZhSize = theme.textTheme.bodyMedium?.fontSize ?? 14.0;
    final enFontSize = baseEnSize * fontScale;
    final zhFontSize = baseZhSize * fontScale;

    return Semantics(
      key: ValueKey('subtitle_cue_${cue.idx}'),
      container: true,
      selected: isActive,
      button: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          color: isActive
              ? colors.primaryContainer.withValues(alpha: 0.65)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            onLongPress: onCollectWord,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 3,
                    height: isActive ? 22 : 0,
                    margin: const EdgeInsets.only(right: 10, top: 2),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showEn)
                          _buildEnglishText(
                            enText: enText,
                            baseStyle: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: enFontSize,
                              fontWeight: isActive
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: enText.isEmpty
                                  ? colors.onSurfaceVariant
                                  : (isActive
                                        ? colors.onPrimaryContainer
                                        : colors.onSurface),
                              height: 1.4,
                            ),
                            colors: colors,
                          ),
                        if (showEn && showZh && zhText.isNotEmpty)
                          const SizedBox(height: 4),
                        if (showZh &&
                            (mode == SubtitleDisplayMode.chineseOnly ||
                                zhText.isNotEmpty))
                          _buildChineseArea(
                            zhText: zhText,
                            zhStyle: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: zhFontSize,
                              fontWeight:
                                  isActive &&
                                      mode == SubtitleDisplayMode.chineseOnly
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: isActive
                                  ? colors.onPrimaryContainer.withValues(
                                      alpha: 0.85,
                                    )
                                  : colors.onSurfaceVariant,
                              height: 1.35,
                            ),
                            colors: colors,
                            theme: theme,
                          ),
                      ],
                    ),
                  ),
                  if (onToggleFavorite != null || onCollectWord != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onCollectWord != null)
                          IconButton(
                            key: ValueKey('fav_word_${cue.idx}'),
                            icon: Icon(
                              Icons.bookmark_add_outlined,
                              size: 19,
                              color: colors.onSurfaceVariant,
                            ),
                            tooltip: '收藏生词',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: onCollectWord,
                          ),
                        if (onToggleFavorite != null)
                          IconButton(
                            key: ValueKey('fav_star_${cue.idx}'),
                            icon: Icon(
                              isFavorited ? Icons.star : Icons.star_outline,
                              size: 20,
                              color: isFavorited
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                            tooltip: isFavorited ? '取消收藏难句' : '收藏难句',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: onToggleFavorite,
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
