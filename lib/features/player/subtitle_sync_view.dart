import 'dart:async';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/settings/app_settings.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../favorites/favorite_utils.dart';
import '../settings/settings_providers.dart';
import 'player_providers.dart';

/// 字幕同步列表：
/// - 订阅 M2 的实时进度流，用二分查找定位当前句并自动滚动至视口舒适区域；
/// - 用户手动上下滑动时自动暂停跟随（不与用户抢屏幕），并浮出「回到当前句」按钮；
/// - 点击任意一句立即跳转播放并恢复自动跟随；
/// - 支持行内星标收藏/取消难句，点击当前句英文单词快速收藏生词，以及长按字幕选词收藏。
class SubtitleSyncView extends ConsumerStatefulWidget {
  const SubtitleSyncView({
    super.key,
    required this.cues,
    required this.mode,
    required this.onCueTap,
    this.subtitleOffsetMs = 0,
    this.hideChineseSpoiler = false,
    this.clozeMode = false,
    this.favoritedStartMs = const {},
    this.onToggleSentenceFavorite,
    this.onCollectWord,
    this.onWordTap,
    this.onOpenDictation,
    this.onOpenShadowing,
  });

  final List<TimedSubtitle> cues;
  final SubtitleDisplayMode mode;
  final ValueChanged<TimedSubtitle> onCueTap;
  final int subtitleOffsetMs;
  final bool hideChineseSpoiler;
  final bool clozeMode;
  final Set<int> favoritedStartMs;
  final ValueChanged<TimedSubtitle>? onToggleSentenceFavorite;
  final ValueChanged<TimedSubtitle>? onCollectWord;
  final void Function(TimedSubtitle cue, String word)? onWordTap;
  final ValueChanged<TimedSubtitle>? onOpenDictation;
  final ValueChanged<TimedSubtitle>? onOpenShadowing;

  @override
  ConsumerState<SubtitleSyncView> createState() => _SubtitleSyncViewState();
}

class _SubtitleSyncViewState extends ConsumerState<SubtitleSyncView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};
  final Map<int, double> _itemHeights = {};
  final Set<int> _revealedCueIndices = {};
  final Set<String> _revealedClozeKeys = {};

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
      _revealedClozeKeys.clear();
      _autoFollow = true;
      _lastActiveIndex = -1;
    } else if (oldWidget.mode != widget.mode ||
        oldWidget.hideChineseSpoiler != widget.hideChineseSpoiler ||
        oldWidget.clozeMode != widget.clozeMode) {
      // 切换双语/单语、防剧透或挖空状态会改变每行高度，清空高度缓存以便下次估算更准确。
      _itemHeights.clear();
      if (!widget.hideChineseSpoiler) {
        _revealedCueIndices.clear();
      }
      if (!widget.clozeMode) {
        _revealedClozeKeys.clear();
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
      final scrollDuration = HearTraceDurations.of(
        context,
        HearTraceDurations.scroll,
      );
      final refineDuration = HearTraceDurations.of(
        context,
        HearTraceDurations.scrollRefine,
      );
      final mountedCtx = _itemKeys[index]?.currentContext;
      if (mountedCtx != null && mountedCtx.mounted) {
        _recordRenderedHeight(index);
        await Scrollable.ensureVisible(
          mountedCtx,
          alignment: 0.32,
          duration: scrollDuration,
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
          duration: refineDuration,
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
                  onWordTap: widget.onWordTap == null || !hasEnglishWords
                      ? null
                      : (word) => widget.onWordTap!(cue, word),
                  clozeMode: widget.clozeMode,
                  revealedClozeWordIndices: {
                    for (final key in _revealedClozeKeys)
                      if (key.startsWith('${cue.idx}_'))
                        int.parse(key.substring('${cue.idx}_'.length)),
                  },
                  onRevealClozeWord: (wordIdx) {
                    setState(() {
                      _revealedClozeKeys.add('${cue.idx}_$wordIdx');
                    });
                  },
                  onOpenDictation:
                      widget.clozeMode &&
                          isActive &&
                          widget.onOpenDictation != null &&
                          selectClozeWordIndices(tokenizeSubtitleLine(cue.en))
                              .isNotEmpty
                      ? () => widget.onOpenDictation!(cue)
                      : null,
                  onOpenShadowing:
                      isActive &&
                          widget.onOpenShadowing != null &&
                          hasEnglishWords
                      ? () => widget.onOpenShadowing!(cue)
                      : null,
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
    required this.clozeMode,
    required this.revealedClozeWordIndices,
    required this.onRevealClozeWord,
    this.onToggleRevealChinese,
    this.onToggleFavorite,
    this.onCollectWord,
    this.onWordTap,
    this.onOpenDictation,
    this.onOpenShadowing,
  });

  final TimedSubtitle cue;
  final SubtitleDisplayMode mode;
  final double fontScale;
  final bool isActive;
  final int positionMs;
  final bool isChineseHidden;
  final bool isFavorited;
  final VoidCallback onTap;
  final bool clozeMode;
  final Set<int> revealedClozeWordIndices;
  final ValueChanged<int> onRevealClozeWord;
  final VoidCallback? onToggleRevealChinese;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onCollectWord;
  final ValueChanged<String>? onWordTap;
  final VoidCallback? onOpenDictation;
  final VoidCallback? onOpenShadowing;

  Widget _buildEnglishText({
    required String enText,
    required TextStyle? baseStyle,
    required ColorScheme colors,
    required HearTraceColors htColors,
  }) {
    if (enText.isEmpty) {
      return Text('（本句无英文字幕）', style: baseStyle);
    }
    if (!isActive && !clozeMode) {
      return Text(enText, style: baseStyle);
    }
    final activeWordIdx = isActive ? findActiveWordIndex(cue, positionMs) : -1;
    if (!clozeMode && activeWordIdx < 0 && onWordTap == null) {
      return Text(enText, style: baseStyle);
    }
    return _ActiveEnglishText(
      enText: enText,
      isActive: isActive,
      activeWordIdx: activeWordIdx,
      baseStyle: baseStyle,
      colors: colors,
      htColors: htColors,
      onWordTap: isActive ? onWordTap : null,
      clozeMode: clozeMode,
      revealedClozeWordIndices: revealedClozeWordIndices,
      onRevealClozeWord: onRevealClozeWord,
    );
  }

  Widget _buildChineseArea({
    required String zhText,
    required TextStyle? zhStyle,
    required ColorScheme colors,
    required ThemeData theme,
  }) {
    if (isChineseHidden && zhText.isNotEmpty) {
      return Semantics(
        button: true,
        label: '点击显示译文',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('reveal_zh_${cue.idx}'),
            borderRadius: BorderRadius.circular(HearTraceRadii.sm),
            onTap: onToggleRevealChinese,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kHearTraceMinTouchTarget,
                minHeight: kHearTraceMinTouchTarget,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearTraceSpacing.md,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(HearTraceRadii.sm),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.visibility_outlined,
                        size: 16,
                        color: colors.onSurface,
                      ),
                      const SizedBox(width: HearTraceSpacing.xs),
                      Text(
                        '点击显示译文',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final textWidget = Text(
      zhText.isNotEmpty ? zhText : '（本句无中文字幕）',
      style: zhStyle,
    );
    if (onToggleRevealChinese != null && zhText.isNotEmpty) {
      return InkWell(
        key: ValueKey('hide_zh_${cue.idx}'),
        borderRadius: BorderRadius.circular(HearTraceRadii.sm),
        onTap: onToggleRevealChinese,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: textWidget,
        ),
      );
    }
    return textWidget;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final htColors = HearTraceColors.of(context);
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
        padding: const EdgeInsets.symmetric(vertical: HearTraceSpacing.xs),
        child: Material(
          color: isActive ? htColors.activeCueSurface : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(HearTraceRadii.md),
            side: isActive
                ? BorderSide(color: htColors.activeCueBorder)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(HearTraceRadii.md),
            onTap: onTap,
            onLongPress: onCollectWord,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                HearTraceSpacing.md,
                HearTraceSpacing.md,
                isActive ? HearTraceSpacing.md : HearTraceSpacing.xs,
                isActive ? HearTraceSpacing.xs : HearTraceSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedContainer(
                        duration: HearTraceDurations.of(
                          context,
                          HearTraceDurations.fast,
                        ),
                        width: 3,
                        height: isActive ? 22 : 0,
                        margin: const EdgeInsets.only(
                          right: HearTraceSpacing.md,
                          top: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(
                            HearTraceRadii.xs,
                          ),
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
                                            ? htColors.activeCueText
                                            : htColors.inactiveCueEn),
                                  height: 1.45,
                                ),
                                colors: colors,
                                htColors: htColors,
                              ),
                            if (showEn && showZh && zhText.isNotEmpty)
                              const SizedBox(height: HearTraceSpacing.xs),
                            if (showZh &&
                                (mode == SubtitleDisplayMode.chineseOnly ||
                                    zhText.isNotEmpty))
                              _buildChineseArea(
                                zhText: zhText,
                                zhStyle: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: zhFontSize,
                                  fontWeight:
                                      isActive &&
                                          mode ==
                                              SubtitleDisplayMode.chineseOnly
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: isActive
                                      ? htColors.activeCueSecondary
                                      : htColors.inactiveCueZh,
                                  height: 1.40,
                                ),
                                colors: colors,
                                theme: theme,
                              ),
                          ],
                        ),
                      ),
                      if (!isActive &&
                          (onCollectWord != null || onToggleFavorite != null))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (onCollectWord != null)
                              IconButton(
                                key: ValueKey('fav_word_${cue.idx}'),
                                icon: Icon(
                                  Icons.bookmark_add_outlined,
                                  size: 20,
                                  color: htColors.inactiveCueIcon,
                                ),
                                tooltip: '收藏生词',
                                constraints: const BoxConstraints(
                                  minWidth: kHearTraceMinTouchTarget,
                                  minHeight: kHearTraceMinTouchTarget,
                                ),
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
                                      : htColors.inactiveCueIcon,
                                ),
                                tooltip: isFavorited ? '取消收藏难句' : '收藏难句',
                                constraints: const BoxConstraints(
                                  minWidth: kHearTraceMinTouchTarget,
                                  minHeight: kHearTraceMinTouchTarget,
                                ),
                                onPressed: onToggleFavorite,
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (isActive &&
                      (onOpenShadowing != null ||
                          onOpenDictation != null ||
                          onCollectWord != null ||
                          onToggleFavorite != null)) ...[
                    const SizedBox(height: HearTraceSpacing.xs),
                    Padding(
                      padding: const EdgeInsets.only(left: 15),
                      child: Wrap(
                        spacing: HearTraceSpacing.sm,
                        runSpacing: 0,
                        children: [
                          if (onOpenShadowing != null)
                            _CueActionPill(
                              key: ValueKey('shadowing_btn_${cue.idx}'),
                              icon: Icons.mic_none,
                              label: '跟读',
                              tooltip: '单句跟读与评分',
                              highlighted: true,
                              onTap: onOpenShadowing!,
                            ),
                          if (onOpenDictation != null)
                            _CueActionPill(
                              key: ValueKey('dictation_check_${cue.idx}'),
                              icon: Icons.edit_note,
                              label: '听写',
                              tooltip: '听写拼写核对',
                              highlighted: true,
                              onTap: onOpenDictation!,
                            ),
                          if (onCollectWord != null)
                            _CueActionPill(
                              key: ValueKey('fav_word_${cue.idx}'),
                              icon: Icons.bookmark_add_outlined,
                              label: '收词',
                              tooltip: '收藏生词',
                              onTap: onCollectWord!,
                            ),
                          if (onToggleFavorite != null)
                            _CueActionPill(
                              key: ValueKey('fav_star_${cue.idx}'),
                              icon: isFavorited
                                  ? Icons.star
                                  : Icons.star_outline,
                              label: isFavorited ? '已收藏' : '收藏',
                              tooltip: isFavorited ? '取消收藏难句' : '收藏难句',
                              highlighted: isFavorited,
                              onTap: onToggleFavorite!,
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 当前激活句底部的轻量胶囊操作按钮：视觉紧凑，外层触控热区严格 ≥48×48dp，焦点态显示 2dp 边框。
class _CueActionPill extends StatefulWidget {
  const _CueActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  State<_CueActionPill> createState() => _CueActionPillState();
}

class _CueActionPillState extends State<_CueActionPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final htColors = HearTraceColors.of(context);
    final fg = widget.highlighted
        ? htColors.cueActionHighlightForeground
        : htColors.cueActionForeground;
    final bg = widget.highlighted
        ? htColors.cueActionHighlightSurface
        : htColors.cueActionSurface;

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(HearTraceRadii.pill),
            onTap: widget.onTap,
            onFocusChange: (focused) {
              if (_focused != focused) {
                setState(() => _focused = focused);
              }
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kHearTraceMinTouchTarget,
                minHeight: kHearTraceMinTouchTarget,
              ),
              child: Align(
                alignment: Alignment.center,
                widthFactor: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearTraceSpacing.md,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(HearTraceRadii.pill),
                    border: Border.all(
                      color: _focused
                          ? colors.primary
                          : htColors.cueActionBorder,
                      width: _focused ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(widget.icon, size: 16, color: fg),
                      const SizedBox(width: HearTraceSpacing.xs),
                      Text(
                        widget.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: fg,
                          fontWeight: widget.highlighted
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 英文字幕富文本渲染：支持当前句逐词同步光标高亮（锁定统一字重消除折行跳动）、轻点单词收藏，以及关键词挖空（点空位揭晓）。
class _ActiveEnglishText extends StatefulWidget {
  const _ActiveEnglishText({
    required this.enText,
    required this.isActive,
    required this.activeWordIdx,
    required this.baseStyle,
    required this.colors,
    required this.htColors,
    required this.clozeMode,
    required this.revealedClozeWordIndices,
    required this.onRevealClozeWord,
    this.onWordTap,
  });

  final String enText;
  final bool isActive;
  final int activeWordIdx;
  final TextStyle? baseStyle;
  final ColorScheme colors;
  final HearTraceColors htColors;
  final bool clozeMode;
  final Set<int> revealedClozeWordIndices;
  final ValueChanged<int> onRevealClozeWord;
  final ValueChanged<String>? onWordTap;

  @override
  State<_ActiveEnglishText> createState() => _ActiveEnglishTextState();
}

class _ActiveEnglishTextState extends State<_ActiveEnglishText> {
  late List<SubtitleToken> _tokens;
  late Set<int> _clozeWordIndices;
  final List<TapGestureRecognizer?> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _rebuildRecognizers();
  }

  @override
  void didUpdateWidget(covariant _ActiveEnglishText oldWidget) {
    super.didUpdateWidget(oldWidget);
    final revealedChanged =
        oldWidget.revealedClozeWordIndices.length !=
            widget.revealedClozeWordIndices.length ||
        !oldWidget.revealedClozeWordIndices.containsAll(
          widget.revealedClozeWordIndices,
        );
    if (oldWidget.enText != widget.enText ||
        oldWidget.clozeMode != widget.clozeMode ||
        oldWidget.isActive != widget.isActive ||
        revealedChanged ||
        (oldWidget.onWordTap == null) != (widget.onWordTap == null)) {
      _disposeRecognizers();
      _rebuildRecognizers();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r?.dispose();
    }
    _recognizers.clear();
  }

  void _rebuildRecognizers() {
    _tokens = tokenizeSubtitleLine(widget.enText);
    _clozeWordIndices = widget.clozeMode
        ? selectClozeWordIndices(_tokens)
        : const {};
    _recognizers.clear();
    var wordCursor = 0;
    for (final token in _tokens) {
      if (!token.isWord) {
        _recognizers.add(null);
        continue;
      }
      final wordIdx = wordCursor++;
      final isBlank =
          widget.clozeMode &&
          _clozeWordIndices.contains(wordIdx) &&
          !widget.revealedClozeWordIndices.contains(wordIdx);
      if (isBlank) {
        _recognizers.add(
          TapGestureRecognizer()
            ..onTap = () => widget.onRevealClozeWord(wordIdx),
        );
        continue;
      }
      if (!widget.isActive || widget.onWordTap == null) {
        _recognizers.add(null);
        continue;
      }
      final extracted = extractEnglishWords(token.text);
      if (extracted.isEmpty) {
        _recognizers.add(null);
        continue;
      }
      final word = extracted.first;
      _recognizers.add(
        TapGestureRecognizer()..onTap = () => widget.onWordTap?.call(word),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final htColors = widget.htColors;
    final activeWordIdx = widget.activeWordIdx;
    final lockedWeight = widget.isActive ? FontWeight.w600 : FontWeight.w400;
    var wordCursor = 0;

    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < _tokens.length; i++)
            if (!_tokens[i].isWord)
              TextSpan(text: _tokens[i].text)
            else
              () {
                final idx = wordCursor++;
                final recognizer = _recognizers[i];
                final isBlank =
                    widget.clozeMode &&
                    _clozeWordIndices.contains(idx) &&
                    !widget.revealedClozeWordIndices.contains(idx);
                final isRevealedCloze =
                    widget.clozeMode &&
                    _clozeWordIndices.contains(idx) &&
                    widget.revealedClozeWordIndices.contains(idx);

                final displayText = isBlank
                    ? maskClozeWord(_tokens[i].text)
                    : _tokens[i].text;

                TextStyle? spanStyle;
                if (isBlank) {
                  spanStyle = TextStyle(
                    color: htColors.clozeBlankText,
                    fontWeight: lockedWeight,
                    backgroundColor: htColors.clozeBlankBackground,
                  );
                } else if (isRevealedCloze) {
                  spanStyle = TextStyle(
                    color: colors.tertiary,
                    fontWeight: lockedWeight,
                    decoration: TextDecoration.underline,
                    decorationColor: colors.tertiary,
                  );
                } else if (widget.isActive && activeWordIdx >= 0) {
                  // 全句锁定同一字重，仅切换实色前景与当前词背景，杜绝逐词移动引起的折行跳动。
                  if (idx == activeWordIdx) {
                    spanStyle = TextStyle(
                      color: htColors.activeWordText,
                      fontWeight: lockedWeight,
                      backgroundColor: htColors.activeWordBackground,
                    );
                  } else if (idx < activeWordIdx) {
                    spanStyle = TextStyle(
                      color: htColors.activeCueText,
                      fontWeight: lockedWeight,
                    );
                  } else {
                    spanStyle = TextStyle(
                      color: htColors.activeCueUpcomingText,
                      fontWeight: lockedWeight,
                    );
                  }
                }
                return TextSpan(
                  text: displayText,
                  style: spanStyle,
                  recognizer: recognizer,
                );
              }(),
        ],
      ),
      style: widget.baseStyle,
    );
  }
}
