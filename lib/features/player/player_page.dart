import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_models.dart';
import 'player_providers.dart';
import 'player_state.dart';

/// 基础播放器页面：支持播放/暂停、进度条拖动、快退/快进 5 秒、0.5–2.0 倍速调节。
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final maxMs = state.duration.inMilliseconds.toDouble();
    final effectiveMs =
        (_draggingMs ?? state.position.inMilliseconds.toDouble()).clamp(
          0.0,
          maxMs > 0 ? maxMs : 1.0,
        );
    final displayPosition = Duration(milliseconds: effectiveMs.round());

    return Scaffold(
      appBar: AppBar(title: const Text('播放器'), centerTitle: true),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 132,
                          height: 132,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Icon(
                            state.playing ? Icons.graphic_eq : Icons.headphones,
                            size: 60,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          track?.title ?? '未选择音频',
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          (track?.cueCount ?? 0) > 0
                              ? '已关联 ${track!.cueCount} 句字幕'
                              : '纯音频播放',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (state.errorMessage != null) ...[
                          const SizedBox(height: 16),
                          _ErrorBanner(
                            message: state.errorMessage!,
                            onRetry: track == null
                                ? null
                                : () => ctl.openTrack(track),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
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
              const SizedBox(height: 16),
              _TransportControls(
                state: state,
                onRewind: () => unawaited(ctl.skipBackward()),
                onTogglePlay: () => unawaited(ctl.togglePlayPause()),
                onForward: () => unawaited(ctl.skipForward()),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.speed, size: 18),
                    label: Text(formatSpeed(state.speed)),
                    tooltip: '调节倍速',
                    onPressed: () => _showSpeedSheet(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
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
  });

  final PlayerState state;
  final VoidCallback onRewind;
  final VoidCallback onTogglePlay;
  final VoidCallback onForward;

  @override
  Widget build(BuildContext context) {
    final enabled = state.hasTrack && !state.isLoading;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          iconSize: 32,
          tooltip: '快退 ${kSeekStep.inSeconds} 秒',
          onPressed: enabled ? onRewind : null,
          icon: const Icon(Icons.replay_5),
        ),
        const SizedBox(width: 24),
        SizedBox(
          width: 68,
          height: 68,
          child: IconButton.filled(
            iconSize: 36,
            tooltip: state.playing ? '暂停' : '播放',
            onPressed: enabled ? onTogglePlay : null,
            icon: state.isLoading
                ? SizedBox.square(
                    dimension: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : Icon(state.playing ? Icons.pause : Icons.play_arrow),
          ),
        ),
        const SizedBox(width: 24),
        IconButton(
          iconSize: 32,
          tooltip: '快进 ${kSeekStep.inSeconds} 秒',
          onPressed: enabled ? onForward : null,
          icon: const Icon(Icons.forward_5),
        ),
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
