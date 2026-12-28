import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_models.dart';
import '../../core/subtitle/subtitle_sync.dart';
import 'player_providers.dart';
import 'player_state.dart';
import 'subtitle_sync_view.dart';

/// 播放器页面：支持播放/暂停、进度条拖动、快退/快进 5 秒、0.5–2.0 倍速，
/// 以及实时双语字幕同步高亮、自动滚动、点句跳转与显示模式切换。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.initialTrack});

  /// 从资料库进入时传入；从迷你播放条进入时可为空（直接展示当前正在播放的曲目）。
  final PlaybackTrack? initialTrack;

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
        unawaited(ref.read(playerControllerProvider.notifier).openTrack(track));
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerControllerProvider);
    final ctl = ref.read(playerControllerProvider.notifier);
    final track = state.currentTrack ?? widget.initialTrack;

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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          track?.title ?? '播放器',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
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
                      error: (e, _) => Center(child: Text('字幕读取失败：$e')),
                      data: (cues) {
                        if (cues.isEmpty) {
                          return _NoSubtitleView(
                            title: track.title,
                            playing: state.playing,
                          );
                        }
                        if (state.subtitleMode.isHidden) {
                          return _BlindListeningView(
                            onShowSubtitles: () => unawaited(
                              ctl.setSubtitleMode(
                                SubtitleDisplayMode.bilingual,
                              ),
                            ),
                          );
                        }
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                              child: _SubtitleModeBar(
                                mode: state.subtitleMode,
                                onChanged: (m) =>
                                    unawaited(ctl.setSubtitleMode(m)),
                              ),
                            ),
                            Expanded(
                              child: SubtitleSyncView(
                                cues: cues,
                                mode: state.subtitleMode,
                                onCueTap: (cue) =>
                                    unawaited(ctl.seekToCue(cue)),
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
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ProgressSection(
                    position: displayPosition,
                    duration: state.duration,
                    sliderValue: maxMs > 0 ? effectiveMs : 0,
                    sliderMax: maxMs > 0 ? maxMs : 1,
                    enabled: maxMs > 0 && !state.isLoading,
                    onChangeStart: (v) => setState(() => _draggingMs = v),
                    onChanged: (v) => setState(() => _draggingMs = v),
                    onChangeEnd: (v) {
                      setState(() => _draggingMs = null);
                      unawaited(ctl.seek(Duration(milliseconds: v.round())));
                    },
                  ),
                  const SizedBox(height: 8),
                  _TransportControls(
                    state: state,
                    onRewind: () => unawaited(ctl.skipBackward()),
                    onTogglePlay: () => unawaited(ctl.togglePlayPause()),
                    onForward: () => unawaited(ctl.skipForward()),
                    onSpeedTap: () => _showSpeedSheet(context),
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
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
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

class _BlindListeningView extends StatelessWidget {
  const _BlindListeningView({required this.onShowSubtitles});

  final VoidCallback onShowSubtitles;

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
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.hearing,
                size: 46,
                color: colors.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 18),
            Text('盲听模式', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '字幕已隐藏，专注听力训练',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onShowSubtitles,
              child: const Text('显示字幕'),
            ),
          ],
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
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: colors.onErrorContainer, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 8),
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
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Duration position;
  final Duration duration;
  final double sliderValue;
  final double sliderMax;
  final bool enabled;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final timeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        Slider(
          value: sliderValue.clamp(0.0, sliderMax),
          max: sliderMax,
          onChangeStart: enabled ? onChangeStart : null,
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onChangeEnd : null,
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
    required this.onRewind,
    required this.onTogglePlay,
    required this.onForward,
    required this.onSpeedTap,
  });

  final PlayerState state;
  final VoidCallback onRewind;
  final VoidCallback onTogglePlay;
  final VoidCallback onForward;
  final VoidCallback onSpeedTap;

  @override
  Widget build(BuildContext context) {
    final enabled = state.hasTrack && !state.isLoading;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ActionChip(
          label: Text(formatSpeed(state.speed)),
          tooltip: '调节倍速',
          onPressed: onSpeedTap,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              iconSize: 30,
              tooltip: '快退 ${kSeekStep.inSeconds} 秒',
              onPressed: enabled ? onRewind : null,
              icon: const Icon(Icons.replay_5),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 60,
              height: 60,
              child: IconButton.filled(
                iconSize: 32,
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
            const SizedBox(width: 12),
            IconButton(
              iconSize: 30,
              tooltip: '快进 ${kSeekStep.inSeconds} 秒',
              onPressed: enabled ? onForward : null,
              icon: const Icon(Icons.forward_5),
            ),
          ],
        ),
        // 右侧对称留白，保持主播放按钮视觉居中，后续 M4 可放置循环/盲听快捷入口。
        const SizedBox(width: 64),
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
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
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
