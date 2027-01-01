import 'dart:async';

import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/audio/audio_models.dart';
import '../../core/dictionary/word_dictionary_service.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../favorites/favorite_utils.dart';
import '../favorites/favorites_providers.dart';
import '../review/review_providers.dart';
import '../settings/settings_providers.dart';
import 'player_providers.dart';
import 'player_state.dart';
import 'shadowing_practice_sheet.dart';
import 'subtitle_sync_view.dart';

/// 播放器页面：支持播放/暂停、进度条拖动、0.5–2.0 倍速、双语字幕同步，
/// 以及核心精听控制（单句循环、上一句/下一句、AB 复读、一键盲听与难句/生词收藏）。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.initialTrack, this.initialPosition});

  /// 从资料库或收藏页进入时传入；从迷你播放条进入时可为空（直接展示当前正在播放的曲目）。
  final PlaybackTrack? initialTrack;

  /// 可选初始跳转位置（供收藏原声回跳直接定位至目标句起始时间）。
  final Duration? initialPosition;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  double? _draggingMs;

  @override
  void initState() {
    super.initState();
    final track = widget.initialTrack;
    if (track != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref
              .read(playerControllerProvider.notifier)
              .openTrack(track, startPosition: widget.initialPosition),
        );
      });
    }
  }

  Future<void> _showSpeedSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _SpeedPickerSheet(),
    );
  }

  Future<void> _showToolsSheet(
    BuildContext context, {
    required bool hasSubtitles,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PlayerToolsSheet(hasSubtitles: hasSubtitles),
    );
  }

  Future<void> _showDictationSheet(
    BuildContext context,
    TimedSubtitle cue,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DictationCheckSheet(cue: cue),
    );
  }

  Future<void> _showShadowingSheet(
    BuildContext context,
    PlaybackTrack track,
    TimedSubtitle cue,
    List<TimedSubtitle> allCues,
  ) async {
    final state = ref.read(playerControllerProvider);
    final ctl = ref.read(playerControllerProvider.notifier);
    if (state.playing) {
      await ctl.pause();
    }
    if (!context.mounted) return;

    final idx = allCues.indexOf(cue);
    final nextCue =
        idx >= 0 && idx + 1 < allCues.length ? allCues[idx + 1] : null;
    final startMs = (cue.startMs + state.subtitleOffsetMs).clamp(0, 1 << 30);
    var endMs = cue.endMs > cue.startMs
        ? cue.endMs + state.subtitleOffsetMs
        : (nextCue != null && nextCue.startMs > cue.startMs
              ? nextCue.startMs + state.subtitleOffsetMs
              : startMs + 3000);
    if (endMs <= startMs) {
      endMs = startMs + 3000;
    }
    if (state.duration.inMilliseconds > 0 &&
        endMs > state.duration.inMilliseconds) {
      endMs = state.duration.inMilliseconds;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ShadowingPracticeSheet(
        track: track,
        cue: cue,
        clipStart: Duration(milliseconds: startMs),
        clipEnd: Duration(milliseconds: endMs),
        cues: allCues,
        initialIndex: idx >= 0 ? idx : 0,
        subtitleOffsetMs: state.subtitleOffsetMs,
        trackDurationMs: state.duration.inMilliseconds,
        onSaveSentenceFavorite: () =>
            unawaited(_toggleSentenceFavorite(track, cue)),
        onSaveCueFavorite: (activeCue) =>
            unawaited(_toggleSentenceFavorite(track, activeCue)),
      ),
    );
  }

  Future<void> _toggleSentenceFavorite(
    PlaybackTrack track,
    TimedSubtitle cue,
  ) async {
    try {
      final added = await ref
          .read(favoritesServiceProvider)
          .toggleSentence(
            mediaId: track.mediaId,
            mediaTitle: track.title,
            startMs: cue.startMs,
            endMs: cue.endMs,
            en: cue.en,
            zh: cue.zh,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(added ? '已收藏难句' : '已取消难句收藏'),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('收藏操作失败，请稍后重试'),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _showWordCollectSheet(
    PlaybackTrack track,
    TimedSubtitle cue, {
    String? initialWord,
  }) async {
    final savedWord = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _WordCollectSheet(track: track, cue: cue, initialWord: initialWord),
    );
    if (!mounted || savedWord == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已收藏生词「$savedWord」'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerControllerProvider);
    final ctl = ref.read(playerControllerProvider.notifier);
    final track = state.currentTrack ?? widget.initialTrack;

    ref.listen<PlaybackStatus>(
      playerControllerProvider.select((s) => s.status),
      (prev, next) {
        if (next == PlaybackStatus.completed &&
            prev != PlaybackStatus.completed) {
          final currentTrack = ref.read(playerControllerProvider).currentTrack;
          if (currentTrack != null) {
            unawaited(
              ref
                  .read(reviewScheduleServiceProvider)
                  .scheduleInitialIfAbsent(mediaId: currentTrack.mediaId),
            );
          }
        }
      },
    );

    final maxMs = state.duration.inMilliseconds.toDouble();
    final effectiveMs =
        (_draggingMs ?? state.position.inMilliseconds.toDouble()).clamp(
          0.0,
          maxMs > 0 ? maxMs : 1.0,
        );
    final displayPosition = Duration(milliseconds: effectiveMs.round());

    final subtitlesAsync = track == null
        ? const AsyncValue<List<TimedSubtitle>>.data([])
        : ref.watch(mediaSubtitlesProvider(track.mediaId));
    final cues = subtitlesAsync.asData?.value ?? const <TimedSubtitle>[];
    ctl.setActiveCues(cues);
    final hasSubtitles = cues.isNotEmpty;
    final favoritedStartMs = track == null
        ? const <int>{}
        : (ref
                  .watch(favoritedSentenceStartMsProvider(track.mediaId))
                  .asData
                  ?.value ??
              const <int>{});
    ctl.setFavoritedStartMs(favoritedStartMs);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          track?.title ?? '播放器',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          IconButton(
            key: const ValueKey('player_tools_btn'),
            tooltip: '精听工具',
            onPressed: () =>
                unawaited(_showToolsSheet(context, hasSubtitles: hasSubtitles)),
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.tune),
                if (state.hasAnyToolActive)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: track == null
                  ? const Center(child: Text('未选择音频'))
                  : subtitlesAsync.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (_, _) => Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.subtitles_off_outlined,
                                size: 42,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(height: 10),
                              const Text('字幕读取失败，您仍可正常收听音频'),
                            ],
                          ),
                        ),
                      ),
                      data: (loadedCues) {
                        if (loadedCues.isEmpty) {
                          return _NoSubtitleView(
                            title: track.title,
                            playing: state.playing,
                          );
                        }
                        if (state.subtitleMode.isHidden) {
                          return _BlindListeningView(
                            cues: loadedCues,
                            subtitleOffsetMs: state.subtitleOffsetMs,
                            onShowSubtitles: () =>
                                unawaited(ctl.toggleBlindListening()),
                          );
                        }
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                HearTraceSpacing.lg,
                                HearTraceSpacing.xs,
                                HearTraceSpacing.lg,
                                HearTraceSpacing.xs,
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: HearTraceSpacing.sm,
                                runSpacing: HearTraceSpacing.xs,
                                children: [
                                  _SubtitleModeBar(
                                    mode: state.subtitleMode,
                                    onChanged: (m) =>
                                        unawaited(ctl.setSubtitleMode(m)),
                                  ),
                                  if (state.subtitleMode ==
                                      SubtitleDisplayMode.bilingual)
                                    IconButton.filledTonal(
                                      key: const ValueKey(
                                        'toggle_zh_spoiler_btn',
                                      ),
                                      tooltip: state.hideChineseSpoiler
                                          ? '关闭中文防剧透（显示全部中文）'
                                          : '开启中文防剧透（默认隐藏中文，点按单句显示）',
                                      isSelected: state.hideChineseSpoiler,
                                      constraints: const BoxConstraints(
                                        minWidth: kHearTraceMinTouchTarget,
                                        minHeight: kHearTraceMinTouchTarget,
                                      ),
                                      icon: const Icon(
                                        Icons.visibility_off_outlined,
                                        size: 20,
                                      ),
                                      selectedIcon: const Icon(
                                        Icons.visibility_off,
                                        size: 20,
                                      ),
                                      onPressed: ctl.toggleChineseSpoiler,
                                    ),
                                  if (state.subtitleMode.showsEnglish)
                                    IconButton.filledTonal(
                                      key: const ValueKey('toggle_cloze_btn'),
                                      tooltip: state.clozeMode
                                          ? '关闭关键词挖空'
                                          : '开启关键词挖空 / 听写模式',
                                      isSelected: state.clozeMode,
                                      constraints: const BoxConstraints(
                                        minWidth: kHearTraceMinTouchTarget,
                                        minHeight: kHearTraceMinTouchTarget,
                                      ),
                                      icon: const Icon(
                                        Icons.quiz_outlined,
                                        size: 20,
                                      ),
                                      selectedIcon: const Icon(
                                        Icons.quiz,
                                        size: 20,
                                      ),
                                      onPressed: ctl.toggleClozeMode,
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: SubtitleSyncView(
                                cues: loadedCues,
                                mode: state.subtitleMode,
                                subtitleOffsetMs: state.subtitleOffsetMs,
                                hideChineseSpoiler: state.hideChineseSpoiler,
                                clozeMode: state.clozeMode,
                                favoritedStartMs: favoritedStartMs,
                                onCueTap: (cue) {
                                  final idx = loadedCues.indexOf(cue);
                                  final next =
                                      idx >= 0 && idx + 1 < loadedCues.length
                                      ? loadedCues[idx + 1]
                                      : null;
                                  unawaited(ctl.seekToCue(cue, nextCue: next));
                                },
                                onToggleSentenceFavorite: (cue) => unawaited(
                                  _toggleSentenceFavorite(track, cue),
                                ),
                                onCollectWord: (cue) => unawaited(
                                  _showWordCollectSheet(track, cue),
                                ),
                                onWordTap: (cue, word) => unawaited(
                                  _showWordCollectSheet(
                                    track,
                                    cue,
                                    initialWord: word,
                                  ),
                                ),
                                onOpenDictation: (cue) => unawaited(
                                  _showDictationSheet(context, cue),
                                ),
                                onOpenShadowing: (cue) => unawaited(
                                  _showShadowingSheet(
                                    context,
                                    track,
                                    cue,
                                    loadedCues,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _ErrorBanner(
                  message: state.errorMessage!,
                  onRetry: track == null ? null : () => ctl.openTrack(track),
                ),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.hasAnyToolActive || state.isSentencePausing)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _ActiveToolsStatusStrip(
                        state: state,
                        onOpenTools: () => unawaited(
                          _showToolsSheet(context, hasSubtitles: hasSubtitles),
                        ),
                      ),
                    ),
                  if (state.loopRange != null ||
                      state.hasAbPendingA ||
                      state.favoritesOnlyMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _LoopStatusBanner(
                        state: state,
                        favoritedCount: favoritedStartMs.length,
                        onSelectRepeats: ctl.setSingleCueMaxRepeats,
                        onClear: state.favoritesOnlyMode
                            ? () => unawaited(ctl.toggleFavoritesOnlyMode(cues))
                            : ctl.clearLoopRange,
                      ),
                    ),
                  _ProgressSection(
                    position: displayPosition,
                    duration: state.duration,
                    sliderValue: maxMs > 0 ? effectiveMs : 0,
                    sliderMax: maxMs > 0 ? maxMs : 1,
                    enabled: maxMs > 0 && !state.isLoading,
                    loopRange: state.loopRange,
                    abStart: state.abStart,
                    favoritedStartMs: favoritedStartMs,
                    subtitleOffsetMs: state.subtitleOffsetMs,
                    onChangeStart: (v) => setState(() => _draggingMs = v),
                    onChanged: (v) => setState(() => _draggingMs = v),
                    onChangeEnd: (v) {
                      setState(() => _draggingMs = null);
                      unawaited(ctl.seek(Duration(milliseconds: v.round())));
                    },
                  ),
                  _TransportControls(
                    state: state,
                    hasSubtitles: hasSubtitles,
                    onPrevious: hasSubtitles
                        ? () => unawaited(ctl.previousCue(cues))
                        : () => unawaited(ctl.skipBackward()),
                    onTogglePlay: () => unawaited(ctl.togglePlayPause()),
                    onNext: hasSubtitles
                        ? () => unawaited(ctl.nextCue(cues))
                        : () => unawaited(ctl.skipForward()),
                    onSpeedTap: () => _showSpeedSheet(context),
                  ),
                  const SizedBox(height: 4),
                  _IntensiveControlBar(
                    state: state,
                    hasSubtitles: hasSubtitles,
                    favoritedCount: favoritedStartMs.length,
                    onToggleSingleCueLoop: () =>
                        unawaited(ctl.toggleSingleCueLoop(cues)),
                    onAbRepeatTap: () => unawaited(ctl.handleAbRepeatTap()),
                    onToggleFavoritesOnly: () =>
                        unawaited(ctl.toggleFavoritesOnlyMode(cues)),
                    onToggleBlindListening: () =>
                        unawaited(ctl.toggleBlindListening()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubtitleModeBar extends StatelessWidget {
  const _SubtitleModeBar({required this.mode, required this.onChanged});

  final SubtitleDisplayMode mode;
  final ValueChanged<SubtitleDisplayMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final visibleMode = mode.isHidden ? SubtitleDisplayMode.bilingual : mode;
    return SegmentedButton<SubtitleDisplayMode>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      segments: const [
        ButtonSegment(
          value: SubtitleDisplayMode.bilingual,
          label: Text('中英双语'),
        ),
        ButtonSegment(
          value: SubtitleDisplayMode.englishOnly,
          label: Text('仅英文'),
        ),
        ButtonSegment(
          value: SubtitleDisplayMode.chineseOnly,
          label: Text('仅中文'),
        ),
      ],
      selected: {visibleMode},
      onSelectionChanged: (selection) => onChanged(selection.first),
    );
  }
}

class _LoopStatusBanner extends StatelessWidget {
  const _LoopStatusBanner({
    required this.state,
    required this.favoritedCount,
    required this.onSelectRepeats,
    required this.onClear,
  });

  final PlayerState state;
  final int favoritedCount;
  final ValueChanged<int?> onSelectRepeats;
  final VoidCallback onClear;

  static const List<int?> _repeatOptions = [null, 3, 5];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loop = state.loopRange;

    final String label;
    if (state.favoritesOnlyMode) {
      label = '仅播难句模式 · 循环 $favoritedCount 条收藏难句';
    } else if (state.isSingleCueLooping && loop != null) {
      label = '单句循环 ${formatDuration(loop.start)}–${formatDuration(loop.end)}';
    } else if (state.isAbRepeating && loop != null) {
      label =
          'AB 复读 · A ${formatDuration(loop.start)} – B ${formatDuration(loop.end)}';
    } else if (state.hasAbPendingA) {
      label = 'AB 复读 · 已设 A ${formatDuration(state.abStart!)}（再点设 B）';
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(
        HearTraceSpacing.md,
        HearTraceSpacing.xs,
        HearTraceSpacing.xs,
        HearTraceSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(HearTraceRadii.md),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            state.favoritesOnlyMode
                ? Icons.star
                : (state.isSingleCueLooping ? Icons.repeat_one : Icons.repeat),
            size: 18,
            color: colors.onSecondaryContainer,
          ),
          const SizedBox(width: HearTraceSpacing.sm),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: HearTraceSpacing.xs,
              runSpacing: HearTraceSpacing.xs,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSecondaryContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (state.isSingleCueLooping)
                  for (final count in _repeatOptions)
                    ChoiceChip(
                      label: Text(count == null ? '无限' : '$count次'),
                      selected: state.singleCueMaxRepeats == count,
                      showCheckmark: false,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      padding: const EdgeInsets.symmetric(
                        horizontal: HearTraceSpacing.xs,
                      ),
                      onSelected: (_) => onSelectRepeats(count),
                    ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: state.isSingleCueLooping ? '退出单句循环' : '取消 AB 复读',
            constraints: const BoxConstraints(
              minWidth: kHearTraceMinTouchTarget,
              minHeight: kHearTraceMinTouchTarget,
            ),
            onPressed: onClear,
          ),
        ],
      ),
    );
  }
}

class _IntensiveControlBar extends StatelessWidget {
  const _IntensiveControlBar({
    required this.state,
    required this.hasSubtitles,
    required this.favoritedCount,
    required this.onToggleSingleCueLoop,
    required this.onAbRepeatTap,
    required this.onToggleFavoritesOnly,
    required this.onToggleBlindListening,
  });

  final PlayerState state;
  final bool hasSubtitles;
  final int favoritedCount;
  final VoidCallback onToggleSingleCueLoop;
  final VoidCallback onAbRepeatTap;
  final VoidCallback onToggleFavoritesOnly;
  final VoidCallback onToggleBlindListening;

  String _singleCueLabel() {
    if (!state.isSingleCueLooping) return '单句循环';
    final repeats = state.singleCueMaxRepeats;
    return repeats == null ? '单句 ∞' : '单句 ×$repeats';
  }

  String _abLabel() {
    if (state.isAbRepeating) return '取消 AB';
    if (state.hasAbPendingA) return '设 B 点';
    return 'AB 复读';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = state.hasTrack && !state.isLoading;
    final isBlind = state.subtitleMode.isHidden;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        if (hasSubtitles)
          _IntensiveToggleButton(
            icon: Icons.repeat_one,
            label: _singleCueLabel(),
            selected: state.isSingleCueLooping,
            onPressed: enabled ? onToggleSingleCueLoop : null,
          ),
        _IntensiveToggleButton(
          icon: Icons.repeat,
          label: _abLabel(),
          selected: state.isAbRepeating || state.hasAbPendingA,
          onPressed: enabled ? onAbRepeatTap : null,
        ),
        if (hasSubtitles && favoritedCount > 0)
          _IntensiveToggleButton(
            key: const ValueKey('toggle_favorites_only_btn'),
            icon: state.favoritesOnlyMode ? Icons.star : Icons.star_outline,
            label: state.favoritesOnlyMode
                ? '仅播难句($favoritedCount)'
                : '仅播难句',
            selected: state.favoritesOnlyMode,
            onPressed: enabled ? onToggleFavoritesOnly : null,
          ),
        if (hasSubtitles)
          _IntensiveToggleButton(
            icon: isBlind
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            label: isBlind ? '看字幕' : '盲听',
            selected: isBlind,
            onPressed: onToggleBlindListening,
          ),
      ],
    );
  }
}

class _IntensiveToggleButton extends StatelessWidget {
  const _IntensiveToggleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = ButtonStyle(
      tapTargetSize: MaterialTapTargetSize.padded,
      minimumSize: const WidgetStatePropertyAll(
        Size(kHearTraceMinTouchTarget, 40),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: HearTraceSpacing.md,
          vertical: HearTraceSpacing.sm,
        ),
      ),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: colors.primary, width: 2);
        }
        return selected ? null : BorderSide(color: colors.outline);
      }),
    );
    if (selected) {
      return FilledButton.tonalIcon(
        style: style,
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );
    }
    return OutlinedButton.icon(
      style: style,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

class _NoSubtitleView extends StatelessWidget {
  const _NoSubtitleView({required this.title, required this.playing});

  final String title;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                playing ? Icons.graphic_eq : Icons.headphones,
                size: 52,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            Text(
              '暂无字幕',
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '当前音频未导入字幕，可在导入时附加 SRT / VTT / LRC 字幕以开启同步精听。',
              style: theme.textTheme.bodyMedium?.copyWith(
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

class _BlindListeningView extends ConsumerStatefulWidget {
  const _BlindListeningView({
    required this.cues,
    required this.subtitleOffsetMs,
    required this.onShowSubtitles,
  });

  final List<TimedSubtitle> cues;
  final int subtitleOffsetMs;
  final VoidCallback onShowSubtitles;

  @override
  ConsumerState<_BlindListeningView> createState() =>
      _BlindListeningViewState();
}

class _BlindListeningViewState extends ConsumerState<_BlindListeningView> {
  bool _peeking = false;

  void _setPeeking(bool value) {
    if (_peeking == value) return;
    setState(() => _peeking = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final htColors = HearTraceColors.of(context);
    final fontSize = ref.watch(
      appSettingsProvider.select((s) => s.subtitleFontSize),
    );
    final streamPos = ref.watch(playbackPositionStreamProvider).asData?.value;
    final fallbackPos = ref.watch(
      playerControllerProvider.select((s) => s.position),
    );
    final effectivePositionMs =
        (streamPos ?? fallbackPos).inMilliseconds - widget.subtitleOffsetMs;
    final activeIndex = findActiveCueIndex(widget.cues, effectivePositionMs);
    final activeCue = activeIndex >= 0 ? widget.cues[activeIndex] : null;
    final baseEnSize = theme.textTheme.bodyLarge?.fontSize ?? 16.0;
    final baseZhSize = theme.textTheme.bodyMedium?.fontSize ?? 14.0;

    return Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: HearTraceSpacing.lg,
                vertical: HearTraceSpacing.md,
              ),
              child: _peeking
                  ? Container(
                      key: const ValueKey('blind_peek_card'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(HearTraceSpacing.lg),
                      decoration: BoxDecoration(
                        color: htColors.blindCardSurface,
                        borderRadius: BorderRadius.circular(HearTraceRadii.lg),
                        border: Border.all(color: htColors.blindCardBorder),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (activeCue != null) ...[
                            if (activeCue.en.trim().isNotEmpty)
                              Text(
                                activeCue.en.trim(),
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: baseEnSize * fontSize.scaleFactor,
                                  color: htColors.blindCardText,
                                  fontWeight: FontWeight.w600,
                                  height: 1.45,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            if (activeCue.zh.trim().isNotEmpty) ...[
                              const SizedBox(height: HearTraceSpacing.sm),
                              Text(
                                activeCue.zh.trim(),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: baseZhSize * fontSize.scaleFactor,
                                  color: htColors.blindCardSecondary,
                                  height: 1.40,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ] else
                            Text(
                              '当前时间点暂无字幕',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: htColors.blindCardText,
                              ),
                            ),
                          const SizedBox(height: HearTraceSpacing.md),
                          Text(
                            '松手恢复盲听隐藏',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: htColors.blindCardHint,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(
                              HearTraceRadii.lg,
                            ),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Icon(
                            Icons.hearing,
                            size: 42,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: HearTraceSpacing.lg),
                        Text('盲听模式', style: theme.textTheme.titleLarge),
                        const SizedBox(height: HearTraceSpacing.xs),
                        Text(
                          activeIndex >= 0
                              ? '字幕已隐藏 · 当前第 ${activeIndex + 1} / ${widget.cues.length} 句'
                              : '字幕已隐藏，专注听力训练',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HearTraceSpacing.lg,
            HearTraceSpacing.sm,
            HearTraceSpacing.lg,
            HearTraceSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _BlindPeekButton(
                key: const ValueKey('blind_peek_btn'),
                peeking: _peeking,
                onPeekChanged: _setPeeking,
              ),
              const SizedBox(height: HearTraceSpacing.xs),
              TextButton(
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(
                    Size(kHearTraceMinTouchTarget, kHearTraceMinTouchTarget),
                  ),
                ),
                onPressed: widget.onShowSubtitles,
                child: const Text('显示字幕'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 盲听页「按住偷看当前句」按钮：保留按住偷看/松手隐藏交互，同时支持键盘焦点与语义读屏，热区 ≥48dp。
class _BlindPeekButton extends StatefulWidget {
  const _BlindPeekButton({
    super.key,
    required this.peeking,
    required this.onPeekChanged,
  });

  final bool peeking;
  final ValueChanged<bool> onPeekChanged;

  @override
  State<_BlindPeekButton> createState() => _BlindPeekButtonState();
}

class _BlindPeekButtonState extends State<_BlindPeekButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bg = widget.peeking ? colors.primary : colors.secondaryContainer;
    final fg = widget.peeking ? colors.onPrimary : colors.onSecondaryContainer;

    return Semantics(
      button: true,
      label: widget.peeking ? '松手恢复隐藏' : '按住偷看当前句',
      child: Focus(
        onFocusChange: (focused) {
          if (_focused != focused) {
            setState(() => _focused = focused);
          }
        },
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onPeekChanged(!widget.peeking);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(HearTraceRadii.pill),
            onTapDown: (_) => widget.onPeekChanged(true),
            onTapUp: (_) => widget.onPeekChanged(false),
            onTapCancel: () => widget.onPeekChanged(false),
            child: AnimatedContainer(
              duration: HearTraceDurations.of(
                context,
                HearTraceDurations.fast,
              ),
              constraints: const BoxConstraints(
                minWidth: kHearTraceMinTouchTarget,
                minHeight: kHearTraceMinTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: HearTraceSpacing.xl,
                vertical: HearTraceSpacing.md,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(HearTraceRadii.pill),
                border: Border.all(
                  color: _focused
                      ? colors.primary
                      : (widget.peeking
                            ? colors.primary
                            : colors.outlineVariant),
                  width: _focused ? 2 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    widget.peeking
                        ? Icons.visibility
                        : Icons.visibility_outlined,
                    size: 18,
                    color: fg,
                  ),
                  const SizedBox(width: HearTraceSpacing.sm),
                  Flexible(
                    child: Text(
                      widget.peeking ? '松手恢复隐藏' : '按住偷看当前句',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HearTraceSpacing.md,
        vertical: HearTraceSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(HearTraceRadii.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: colors.onErrorContainer, size: 20),
          const SizedBox(width: HearTraceSpacing.sm),
          Flexible(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: HearTraceSpacing.sm),
            TextButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ],
      ),
    );
  }
}

class _ProgressSection extends StatelessWidget {
  const _ProgressSection({
    required this.position,
    required this.duration,
    required this.sliderValue,
    required this.sliderMax,
    required this.enabled,
    required this.loopRange,
    required this.abStart,
    required this.favoritedStartMs,
    required this.subtitleOffsetMs,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Duration position;
  final Duration duration;
  final double sliderValue;
  final double sliderMax;
  final bool enabled;
  final LoopRange? loopRange;
  final Duration? abStart;
  final Set<int> favoritedStartMs;
  final int subtitleOffsetMs;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final timeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final totalMs = duration.inMilliseconds;
    final hasRange = loopRange != null || abStart != null;
    final showTimelineBar =
        totalMs > 0 && (hasRange || favoritedStartMs.isNotEmpty);

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            trackHeight: 3,
          ),
          child: Slider(
            value: sliderValue.clamp(0.0, sliderMax),
            max: sliderMax,
            onChangeStart: enabled ? onChangeStart : null,
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled ? onChangeEnd : null,
          ),
        ),
        if (showTimelineBar)
          Padding(
            key: hasRange
                ? const ValueKey('ab_range_indicator')
                : const ValueKey('favorite_markers_bar'),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return SizedBox(
                  height: 6,
                  width: width,
                  child: Stack(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      if (loopRange != null)
                        Positioned(
                          left:
                              (loopRange!.start.inMilliseconds / totalMs).clamp(
                                0.0,
                                1.0,
                              ) *
                              width,
                          width:
                              (((loopRange!.end.inMilliseconds -
                                              loopRange!.start.inMilliseconds) /
                                          totalMs) *
                                      width)
                                  .clamp(4.0, width),
                          top: 0,
                          bottom: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        )
                      else if (abStart != null)
                        Positioned(
                          left:
                              ((abStart!.inMilliseconds / totalMs).clamp(
                                            0.0,
                                            1.0,
                                          ) *
                                          width -
                                      3)
                                  .clamp(0.0, width - 6),
                          width: 6,
                          top: 0,
                          bottom: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.tertiary,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      for (final startMs in favoritedStartMs)
                        Positioned(
                          key: ValueKey('fav_marker_$startMs'),
                          left:
                              (((startMs + subtitleOffsetMs) / totalMs).clamp(
                                            0.0,
                                            1.0,
                                          ) *
                                          width -
                                      3)
                                  .clamp(0.0, (width - 6).clamp(0.0, width)),
                          top: 0,
                          bottom: 0,
                          width: 6,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.tertiary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDuration(position), style: timeStyle),
              Text(formatDuration(duration), style: timeStyle),
            ],
          ),
        ),
      ],
    );
  }
}

class _TransportControls extends StatelessWidget {
  const _TransportControls({
    required this.state,
    required this.hasSubtitles,
    required this.onPrevious,
    required this.onTogglePlay,
    required this.onNext,
    required this.onSpeedTap,
  });

  final PlayerState state;
  final bool hasSubtitles;
  final VoidCallback onPrevious;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onSpeedTap;

  @override
  Widget build(BuildContext context) {
    final enabled = state.hasTrack && !state.isLoading;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ActionChip(
                label: Text(formatSpeed(state.speed)),
                tooltip: '调节倍速',
                onPressed: onSpeedTap,
              ),
            ),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              iconSize: 30,
              constraints: const BoxConstraints(
                minWidth: kHearTraceMinTouchTarget,
                minHeight: kHearTraceMinTouchTarget,
              ),
              tooltip: hasSubtitles ? '上一句' : '快退 ${kSeekStep.inSeconds} 秒',
              onPressed: enabled ? onPrevious : null,
              icon: Icon(hasSubtitles ? Icons.skip_previous : Icons.replay_5),
            ),
            const SizedBox(width: HearTraceSpacing.sm),
            SizedBox(
              width: 52,
              height: 52,
              child: IconButton.filled(
                iconSize: 28,
                tooltip: state.playing ? '暂停' : '播放',
                onPressed: enabled ? onTogglePlay : null,
                icon: state.isLoading
                    ? SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      )
                    : Icon(state.playing ? Icons.pause : Icons.play_arrow),
              ),
            ),
            const SizedBox(width: HearTraceSpacing.sm),
            IconButton(
              iconSize: 30,
              constraints: const BoxConstraints(
                minWidth: kHearTraceMinTouchTarget,
                minHeight: kHearTraceMinTouchTarget,
              ),
              tooltip: hasSubtitles ? '下一句' : '快进 ${kSeekStep.inSeconds} 秒',
              onPressed: enabled ? onNext : null,
              icon: Icon(hasSubtitles ? Icons.skip_next : Icons.forward_5),
            ),
          ],
        ),
        const Expanded(child: SizedBox.shrink()),
      ],
    );
  }
}

class _SpeedPickerSheet extends ConsumerWidget {
  const _SpeedPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(playerControllerProvider.select((s) => s.speed));
    final ctl = ref.read(playerControllerProvider.notifier);
    final theme = Theme.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HearTraceSpacing.xl,
          0,
          HearTraceSpacing.xl,
          HearTraceSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('播放倍速', style: theme.textTheme.titleMedium),
                Text(
                  formatSpeed(speed),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in kPlaybackSpeedPresets)
                  ChoiceChip(
                    label: Text(formatSpeed(preset)),
                    selected: (speed - preset).abs() < 0.01,
                    onSelected: (_) => unawaited(ctl.setSpeed(preset)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Slider(
              value: speed,
              min: kMinPlaybackSpeed,
              max: kMaxPlaybackSpeed,
              divisions: 30,
              label: formatSpeed(speed),
              onChanged: (v) => unawaited(ctl.setSpeed(v)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatSpeed(kMinPlaybackSpeed),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  formatSpeed(kMaxPlaybackSpeed),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WordCollectSheet extends ConsumerStatefulWidget {
  const _WordCollectSheet({
    required this.track,
    required this.cue,
    this.initialWord,
  });

  final PlaybackTrack track;
  final TimedSubtitle cue;
  final String? initialWord;

  @override
  ConsumerState<_WordCollectSheet> createState() => _WordCollectSheetState();
}

class _WordCollectSheetState extends ConsumerState<_WordCollectSheet> {
  final TextEditingController _noteCtl = TextEditingController();
  late final List<String> _words;
  String? _selectedWord;
  bool _saving = false;
  bool _lookingUp = false;
  WordLookupEntry? _lookupEntry;
  int _lookupSeq = 0;

  @override
  void initState() {
    super.initState();
    _words = extractEnglishWords(widget.cue.en);
    final initial = widget.initialWord?.trim();
    if (initial != null && initial.isNotEmpty) {
      final lower = initial.toLowerCase();
      for (final w in _words) {
        if (w.toLowerCase() == lower) {
          _selectedWord = w;
          break;
        }
      }
      _selectedWord ??= initial;
    }
    if (_selectedWord != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedWord != null) {
          unawaited(_lookupWord(_selectedWord!));
        }
      });
    }
  }

  @override
  void dispose() {
    _noteCtl.dispose();
    super.dispose();
  }

  Future<void> _lookupWord(String word, {bool? forceOnline}) async {
    final seq = ++_lookupSeq;
    final dict = ref.read(wordDictionaryServiceProvider);
    final allowOnline =
        forceOnline ?? ref.read(appSettingsProvider).onlineDictionaryEnabled;

    // 先同步检查离线词库，避免不必要闪烁。
    final offline = dict.lookupOffline(word);
    if (offline != null) {
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _lookingUp = false;
        _lookupEntry = offline;
      });
      return;
    }

    if (!allowOnline) {
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _lookingUp = false;
        _lookupEntry = null;
      });
      return;
    }

    setState(() {
      _lookingUp = true;
      _lookupEntry = null;
    });
    final entry = await dict.lookup(word, allowOnline: true);
    if (!mounted || seq != _lookupSeq) return;
    setState(() {
      _lookingUp = false;
      _lookupEntry = entry;
    });
  }

  Future<void> _enableOnlineAndLookup(String word) async {
    await ref
        .read(appSettingsProvider.notifier)
        .setOnlineDictionaryEnabled(true);
    if (!mounted) return;
    await _lookupWord(word, forceOnline: true);
  }

  Future<void> _openExternalDict(Uri url) async {
    try {
      await ref.read(externalUrlLauncherProvider)(url);
    } catch (_) {}
  }

  Future<void> _save() async {
    final word = _selectedWord;
    if (word == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(favoritesServiceProvider)
          .saveWord(
            mediaId: widget.track.mediaId,
            mediaTitle: widget.track.title,
            startMs: widget.cue.startMs,
            endMs: widget.cue.endMs,
            word: word,
            en: widget.cue.en,
            zh: widget.cue.zh,
            note: _noteCtl.text,
          );
      if (mounted) Navigator.of(context).pop(word);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final onlineEnabled = ref.watch(
      appSettingsProvider.select((s) => s.onlineDictionaryEnabled),
    );
    final selectedWord = _selectedWord;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('点选单词收藏生词', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.cue.en, style: theme.textTheme.bodyMedium),
                  if (widget.cue.zh.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      widget.cue.zh,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final word in _words)
                  ChoiceChip(
                    label: Text(word),
                    selected: _selectedWord == word,
                    onSelected: (_) {
                      setState(() => _selectedWord = word);
                      unawaited(_lookupWord(word));
                    },
                  ),
              ],
            ),
            if (selectedWord != null) ...[
              const SizedBox(height: 12),
              _WordLookupCard(
                word: selectedWord,
                loading: _lookingUp,
                entry: _lookupEntry,
                onlineEnabled: onlineEnabled,
                onFillNote: _lookupEntry == null
                    ? null
                    : () => setState(() {
                        _noteCtl.text = _lookupEntry!.conciseNote;
                      }),
                onEnableOnline: () =>
                    unawaited(_enableOnlineAndLookup(selectedWord)),
                onOpenEudic: () => unawaited(
                  _openExternalDict(
                    WordDictionaryService.buildEudicWebUrl(selectedWord),
                  ),
                ),
                onOpenCambridge: () => unawaited(
                  _openExternalDict(
                    WordDictionaryService.buildCambridgeWebUrl(selectedWord),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _noteCtl,
              decoration: const InputDecoration(
                labelText: '简短备注（可选，如释义或用法）',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
              minLines: 1,
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _selectedWord == null || _saving ? null : _save,
              child: const Text('收藏生词'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WordLookupCard extends StatelessWidget {
  const _WordLookupCard({
    required this.word,
    required this.loading,
    required this.entry,
    required this.onlineEnabled,
    required this.onEnableOnline,
    required this.onOpenEudic,
    required this.onOpenCambridge,
    this.onFillNote,
  });

  final String word;
  final bool loading;
  final WordLookupEntry? entry;
  final bool onlineEnabled;
  final VoidCallback? onFillNote;
  final VoidCallback onEnableOnline;
  final VoidCallback onOpenEudic;
  final VoidCallback onOpenCambridge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      key: const ValueKey('word_lookup_card'),
      padding: const EdgeInsets.all(HearTraceSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HearTraceRadii.md),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                entry?.word ?? word,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (entry != null && entry!.phonetic.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  entry!.phonetic,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const Spacer(),
              if (entry != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(HearTraceRadii.sm),
                  ),
                  child: Text(
                    entry!.source.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (loading)
            Row(
              children: [
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  '正在查询在线词典...',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            )
          else if (entry != null) ...[
            Text(
              entry!.conciseNote,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
            ),
            if (entry!.example != null) ...[
              const SizedBox(height: 4),
              Text(
                '例句：${entry!.example}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ] else
            Text(
              onlineEnabled
                  ? '离线与在线词典暂未收录该词，可使用外部词典查询'
                  : '离线核心词库未收录该词，可开启在线词典或使用外部词典查询',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (onFillNote != null)
                ActionChip(
                  key: const ValueKey('word_lookup_fill_note_btn'),
                  avatar: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('填入备注'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onFillNote,
                ),
              if (!onlineEnabled && entry == null && !loading)
                ActionChip(
                  key: const ValueKey('word_lookup_enable_online_btn'),
                  avatar: const Icon(Icons.cloud_outlined, size: 15),
                  label: const Text('开启在线查词'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onEnableOnline,
                ),
              ActionChip(
                key: const ValueKey('word_lookup_eudic_btn'),
                avatar: const Icon(Icons.open_in_new, size: 14),
                label: const Text('欧路词典'),
                visualDensity: VisualDensity.compact,
                onPressed: onOpenEudic,
              ),
              ActionChip(
                key: const ValueKey('word_lookup_cambridge_btn'),
                avatar: const Icon(Icons.open_in_new, size: 14),
                label: const Text('剑桥词典'),
                visualDensity: VisualDensity.compact,
                onPressed: onOpenCambridge,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveToolsStatusStrip extends StatelessWidget {
  const _ActiveToolsStatusStrip({
    required this.state,
    required this.onOpenTools,
  });

  final PlayerState state;
  final VoidCallback onOpenTools;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final tags = <String>[];
    if (state.isSentencePausing) {
      tags.add('跟读留白中...');
    } else if (state.sentencePauseMode.isEnabled) {
      tags.add('跟读：${state.sentencePauseMode.label}');
    }
    if (state.sleepTimerPreset == SleepTimerPreset.endOfTrack) {
      tags.add('定时：播完本篇');
    } else if (state.sleepTimerRemaining != null) {
      tags.add('定时：${formatDuration(state.sleepTimerRemaining!)}');
    }
    if (state.subtitleOffsetMs != 0) {
      tags.add('字幕 ${formatSubtitleOffset(state.subtitleOffsetMs)}');
    }
    if (tags.isEmpty) return const SizedBox.shrink();

    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        key: const ValueKey('active_tools_status_strip'),
        borderRadius: BorderRadius.circular(8),
        onTap: onOpenTools,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final tag in tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HearTraceSpacing.sm,
                    vertical: HearTraceSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(HearTraceRadii.sm),
                  ),
                  child: Text(
                    tag,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerToolsSheet extends ConsumerWidget {
  const _PlayerToolsSheet({required this.hasSubtitles});

  final bool hasSubtitles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final ctl = ref.read(playerControllerProvider.notifier);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('精听工具', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            Text(
              '句间跟读停顿',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '每播完一句自动留白或暂停，方便跟读模仿',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final mode in SentencePauseMode.values)
                  ChoiceChip(
                    key: ValueKey('sentence_pause_${mode.name}'),
                    label: Text(mode.label),
                    selected: state.sentencePauseMode == mode,
                    showCheckmark: false,
                    onSelected: (_) => ctl.setSentencePauseMode(mode),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Text(
                  '睡眠定时',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (state.sleepTimerRemaining != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    '剩余 ${formatDuration(state.sleepTimerRemaining!)}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in SleepTimerPreset.values)
                  ChoiceChip(
                    key: ValueKey('sleep_timer_${preset.name}'),
                    label: Text(preset.label),
                    selected: state.sleepTimerPreset == preset,
                    showCheckmark: false,
                    onSelected: (_) => ctl.setSleepTimer(preset),
                  ),
              ],
            ),
            if (hasSubtitles) ...[
              const SizedBox(height: 18),
              Text(
                '字幕时间微调',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '字幕快了点「延后」，字幕慢了点「提前」，按当前音频自动记忆',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    key: const ValueKey('subtitle_offset_minus'),
                    onPressed: () => unawaited(
                      ctl.adjustSubtitleOffsetMs(-kSubtitleOffsetStepMs),
                    ),
                    child: const Text('提前 0.5s'),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        formatSubtitleOffset(state.subtitleOffsetMs),
                        key: const ValueKey('subtitle_offset_value'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    key: const ValueKey('subtitle_offset_plus'),
                    onPressed: () => unawaited(
                      ctl.adjustSubtitleOffsetMs(kSubtitleOffsetStepMs),
                    ),
                    child: const Text('延后 0.5s'),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    key: const ValueKey('subtitle_offset_reset'),
                    onPressed: state.subtitleOffsetMs == 0
                        ? null
                        : () => unawaited(ctl.setSubtitleOffsetMs(0)),
                    child: const Text('重置'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DictationCheckSheet extends StatefulWidget {
  const _DictationCheckSheet({required this.cue});

  final TimedSubtitle cue;

  @override
  State<_DictationCheckSheet> createState() => _DictationCheckSheetState();
}

class _DictationCheckSheetState extends State<_DictationCheckSheet> {
  late final List<SubtitleToken> _tokens;
  late final List<({int blankNum, int wordIdx, String expected})> _blanks;
  late final List<TextEditingController> _controllers;
  bool _checked = false;
  bool _revealedAll = false;

  @override
  void initState() {
    super.initState();
    _tokens = tokenizeSubtitleLine(widget.cue.en);
    final selected = selectClozeWordIndices(_tokens);
    final blanks = <({int blankNum, int wordIdx, String expected})>[];
    var wordCursor = 0;
    for (final token in _tokens) {
      if (!token.isWord) continue;
      final idx = wordCursor++;
      if (selected.contains(idx)) {
        blanks.add((
          blankNum: blanks.length + 1,
          wordIdx: idx,
          expected: extractCoreEnglishWord(token.text),
        ));
      }
    }
    _blanks = blanks;
    _controllers = [
      for (var i = 0; i < blanks.length; i++) TextEditingController(),
    ];
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _previewSentence() {
    final blankNumByWord = {for (final b in _blanks) b.wordIdx: b.blankNum};
    final buf = StringBuffer();
    var wordCursor = 0;
    for (final token in _tokens) {
      if (!token.isWord) {
        buf.write(token.text);
        continue;
      }
      final idx = wordCursor++;
      final num = blankNumByWord[idx];
      if (num != null && !_revealedAll) {
        buf.write('[$num] ${maskClozeWord(token.text)}');
      } else {
        buf.write(token.text);
      }
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('听写拼写核对', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _previewSentence(),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < _blanks.length; i++) ...[
              Builder(
                builder: (_) {
                  final b = _blanks[i];
                  final isCorrect =
                      _checked &&
                      matchesDictationAnswer(_controllers[i].text, b.expected);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      key: ValueKey('dictation_input_${b.blankNum}'),
                      controller: _controllers[i],
                      textInputAction: i == _blanks.length - 1
                          ? TextInputAction.done
                          : TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: '空位 [${b.blankNum}]',
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixIcon: _checked
                            ? Icon(
                                isCorrect ? Icons.check_circle : Icons.cancel,
                                color: isCorrect
                                    ? HearTraceColors.of(
                                        context,
                                      ).successForeground
                                    : colors.error,
                              )
                            : null,
                        helperText: (_checked && !isCorrect) || _revealedAll
                            ? '答案：${b.expected}'
                            : null,
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('dictation_reveal_btn'),
                    onPressed: () => setState(() => _revealedAll = true),
                    child: const Text('显示答案'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('dictation_submit_btn'),
                    onPressed: () => setState(() => _checked = true),
                    child: const Text('核对拼写'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
