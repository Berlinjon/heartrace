import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_models.dart';
import '../../core/pronunciation/pronunciation_models.dart';
import '../../core/recording/voice_recorder_service.dart';
import '../../core/subtitle/subtitle_sync.dart';
import '../library/library_providers.dart';
import '../review/review_providers.dart';
import '../settings/pronunciation_providers.dart';
import '../settings/pronunciation_settings_page.dart';

/// 单句跟读与发音评估面板：
/// - 默认纯离线可用：播原声、录音、听我的录音、原声→我的连播对比；
/// - 支持在面板内直接切换上一句 / 下一句连续刷句，无需反复关闭弹窗；
/// - 若用户已在设置中开启 BYOK 发音评估，则可一键获取总分与词级高亮反馈，并自动写入本地评分记录。
class ShadowingPracticeSheet extends ConsumerStatefulWidget {
  const ShadowingPracticeSheet({
    super.key,
    required this.track,
    required this.cue,
    required this.clipStart,
    required this.clipEnd,
    this.cues,
    this.initialIndex = 0,
    this.subtitleOffsetMs = 0,
    this.trackDurationMs = 0,
    this.recorder,
    this.onCueChanged,
    this.onSaveSentenceFavorite,
    this.onSaveCueFavorite,
  });

  final PlaybackTrack track;
  final TimedSubtitle cue;
  final Duration clipStart;
  final Duration clipEnd;

  /// 可选整篇字幕列表；传入后支持面板内上一句 / 下一句连续跟读。
  final List<TimedSubtitle>? cues;
  final int initialIndex;
  final int subtitleOffsetMs;
  final int trackDurationMs;
  final VoiceRecorderService? recorder;
  final ValueChanged<TimedSubtitle>? onCueChanged;
  final VoidCallback? onSaveSentenceFavorite;
  final ValueChanged<TimedSubtitle>? onSaveCueFavorite;

  @override
  ConsumerState<ShadowingPracticeSheet> createState() =>
      _ShadowingPracticeSheetState();
}

enum _ReplayMode { none, original, user, compare }

class _ShadowingPracticeSheetState
    extends ConsumerState<ShadowingPracticeSheet> {
  late final VoiceRecorderService _recorder;
  late final bool _ownsRecorder;
  ja.AudioPlayer? _previewPlayer;

  ja.AudioPlayer get _player => _previewPlayer ??= ja.AudioPlayer();

  late int _currentIndex;
  bool _recording = false;
  Timer? _recordTicker;
  Duration _recordingElapsed = Duration.zero;
  VoiceRecordingClip? _clip;
  _ReplayMode _replayMode = _ReplayMode.none;

  bool _assessing = false;
  PronunciationResult? _result;
  String? _errorMessage;

  List<TimedSubtitle> get _effectiveCues =>
      widget.cues != null && widget.cues!.isNotEmpty
      ? widget.cues!
      : [widget.cue];

  TimedSubtitle get _currentCue => _effectiveCues[_currentIndex];

  bool get _hasMultipleCues => _effectiveCues.length > 1;

  bool get _canGoPrev => _hasMultipleCues && _currentIndex > 0;

  bool get _canGoNext =>
      _hasMultipleCues && _currentIndex < _effectiveCues.length - 1;

  ({Duration start, Duration end}) _currentClipRange() {
    final cues = widget.cues;
    if (cues == null || cues.isEmpty) {
      return (start: widget.clipStart, end: widget.clipEnd);
    }
    final cue = _currentCue;
    final nextCue = _currentIndex + 1 < cues.length
        ? cues[_currentIndex + 1]
        : null;
    final startMs = (cue.startMs + widget.subtitleOffsetMs).clamp(0, 1 << 30);
    var endMs = cue.endMs > cue.startMs
        ? cue.endMs + widget.subtitleOffsetMs
        : (nextCue != null && nextCue.startMs > cue.startMs
              ? nextCue.startMs + widget.subtitleOffsetMs
              : startMs + 3000);
    if (endMs <= startMs) {
      endMs = startMs + 3000;
    }
    if (widget.trackDurationMs > 0 && endMs > widget.trackDurationMs) {
      endMs = widget.trackDurationMs;
    }
    return (
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
    );
  }

  @override
  void initState() {
    super.initState();
    _ownsRecorder = widget.recorder == null;
    _recorder = widget.recorder ?? RecordVoiceRecorderService();
    _currentIndex = widget.initialIndex.clamp(0, _effectiveCues.length - 1);
  }

  Future<void> _switchToIndex(int nextIndex) async {
    if (_recording || _assessing) return;
    if (nextIndex < 0 || nextIndex >= _effectiveCues.length) return;
    if (nextIndex == _currentIndex) return;

    await _stopPreview();
    final oldClip = _clip;
    if (oldClip != null) {
      unawaited(_recorder.deleteClip(oldClip.filePath));
    }
    if (!mounted) return;
    setState(() {
      _currentIndex = nextIndex;
      _clip = null;
      _result = null;
      _errorMessage = null;
    });
    widget.onCueChanged?.call(_currentCue);
  }

  @override
  void dispose() {
    _recordTicker?.cancel();
    if (_recording) {
      unawaited(_recorder.cancel());
    }
    final oldClip = _clip;
    if (oldClip != null) {
      unawaited(_recorder.deleteClip(oldClip.filePath));
    }
    if (_ownsRecorder) {
      unawaited(_recorder.dispose());
    }
    if (_previewPlayer != null) {
      unawaited(_previewPlayer!.dispose());
    }
    super.dispose();
  }

  Future<void> _stopPreview() async {
    if (_previewPlayer != null) {
      await _previewPlayer!.stop();
    }
    if (mounted && _replayMode != _ReplayMode.none) {
      setState(() => _replayMode = _ReplayMode.none);
    }
  }

  Future<void> _playOriginalClip() async {
    if (_recording) return;
    setState(() {
      _replayMode = _ReplayMode.original;
      _errorMessage = null;
    });
    try {
      final range = _currentClipRange();
      final player = _player;
      await player.stop();
      await player.setAudioSource(
        ja.ClippingAudioSource(
          child: ja.AudioSource.file(widget.track.filePath),
          start: range.start,
          end: range.end,
        ),
      );
      await player.play();
      await player.processingStateStream.firstWhere(
        (s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = '原声片段播放失败，请稍后重试');
      }
    } finally {
      if (mounted && _replayMode == _ReplayMode.original) {
        setState(() => _replayMode = _ReplayMode.none);
      }
    }
  }

  Future<void> _playUserClip() async {
    final clip = _clip;
    if (_recording || clip == null) return;
    setState(() {
      _replayMode = _ReplayMode.user;
      _errorMessage = null;
    });
    try {
      final player = _player;
      await player.stop();
      await player.setFilePath(clip.filePath);
      await player.play();
      await player.processingStateStream.firstWhere(
        (s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = '录音回放失败，请重新录制');
      }
    } finally {
      if (mounted && _replayMode == _ReplayMode.user) {
        setState(() => _replayMode = _ReplayMode.none);
      }
    }
  }

  Future<void> _playCompare() async {
    final clip = _clip;
    if (_recording || clip == null) return;
    setState(() {
      _replayMode = _ReplayMode.compare;
      _errorMessage = null;
    });
    try {
      final range = _currentClipRange();
      final player = _player;
      await player.stop();
      await player.setAudioSource(
        ja.ClippingAudioSource(
          child: ja.AudioSource.file(widget.track.filePath),
          start: range.start,
          end: range.end,
        ),
      );
      await player.play();
      await player.processingStateStream.firstWhere(
        (s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle,
      );
      if (!mounted || _replayMode != _ReplayMode.compare) return;

      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted || _replayMode != _ReplayMode.compare) return;

      await player.setFilePath(clip.filePath);
      await player.play();
      await player.processingStateStream.firstWhere(
        (s) => s == ja.ProcessingState.completed || s == ja.ProcessingState.idle,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = '连播对比失败，请稍后重试');
      }
    } finally {
      if (mounted && _replayMode == _ReplayMode.compare) {
        setState(() => _replayMode = _ReplayMode.none);
      }
    }
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      await _stopRecording();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    await _stopPreview();
    setState(() => _errorMessage = null);

    final granted = await _recorder.hasPermission();
    if (!mounted) return;
    if (!granted) {
      setState(() => _errorMessage = '未获得麦克风权限，请在系统设置中允许听迹访问麦克风');
      return;
    }

    final previous = _clip;
    try {
      await _recorder.start(
        fileNamePrefix: 'm${widget.track.mediaId}_c${_currentCue.idx}',
      );
      if (previous != null) {
        unawaited(_recorder.deleteClip(previous.filePath));
      }
      if (!mounted) return;
      _recordTicker?.cancel();
      setState(() {
        _clip = null;
        _result = null;
        _recording = true;
        _recordingElapsed = Duration.zero;
      });
      _recordTicker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted || !_recording) return;
        setState(() {
          _recordingElapsed += const Duration(milliseconds: 200);
        });
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = '无法启动录音，请检查麦克风是否被其他应用占用');
    }
  }

  Future<void> _stopRecording() async {
    _recordTicker?.cancel();
    _recordTicker = null;
    try {
      final clip = await _recorder.stop();
      if (!mounted) return;
      if (clip == null) {
        setState(() {
          _recording = false;
          _errorMessage = '未生成有效录音，请重试';
        });
        return;
      }
      if (clip.isTooShort) {
        unawaited(_recorder.deleteClip(clip.filePath));
        setState(() {
          _recording = false;
          _clip = null;
          _errorMessage = '录音时间过短（需不少于 0.6 秒），请完整读完本句后再停止';
        });
        return;
      }
      setState(() {
        _recording = false;
        _clip = clip;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recording = false;
        _errorMessage = '结束录音时出现异常，请重试';
      });
    }
  }

  Future<void> _assessPronunciation() async {
    final clip = _clip;
    if (clip == null || _assessing) return;

    final scorer = ref.read(pronunciationScorerProvider);
    if (!scorer.isConfigured) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const PronunciationSettingsPage(),
        ),
      );
      return;
    }

    await _stopPreview();
    setState(() {
      _assessing = true;
      _errorMessage = null;
    });

    try {
      final config = ref.read(pronunciationConfigProvider).asData?.value;
      final cue = _currentCue;
      final result = await scorer.assess(
        wavFile: File(clip.filePath),
        referenceText: cue.en,
        locale: config?.normalizedLocale ?? 'en-US',
      );
      if (!mounted) return;
      setState(() => _result = result);

      // 异步写入本地评分记录与复习排期（不影响前台展示）。
      unawaited(
        ref
            .read(databaseProvider)
            .savePronunciationScore(
              mediaId: widget.track.mediaId,
              startMs: cue.startMs,
              overallScore: result.overallScore,
              accuracyScore: result.accuracyScore,
              fluencyScore: result.fluencyScore,
              completenessScore: result.completenessScore,
              wordResultsJson: jsonEncode(
                result.words.map((w) => w.toJson()).toList(growable: false),
              ),
              provider: result.provider,
            ),
      );
      unawaited(
        ref
            .read(reviewScheduleServiceProvider)
            .recordPronunciationResult(
              mediaId: widget.track.mediaId,
              score: result.overallScore,
            ),
      );
    } on PronunciationException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = '发音评估失败，您仍可先在本地对比原声与自己的录音');
    } finally {
      if (mounted) setState(() => _assessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scorer = ref.watch(pronunciationScorerProvider);
    final hasClip = _clip != null;
    final isReplaying = _replayMode != _ReplayMode.none;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('单句跟读与对比', style: theme.textTheme.titleMedium),
                const Spacer(),
                IconButton(
                  tooltip: '发音评估设置',
                  icon: const Icon(Icons.tune, size: 20),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PronunciationSettingsPage(),
                    ),
                  ),
                ),
              ],
            ),
            if (_hasMultipleCues) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('shadowing_prev_cue_btn'),
                    onPressed: _canGoPrev && !_recording && !_assessing
                        ? () => unawaited(_switchToIndex(_currentIndex - 1))
                        : null,
                    icon: const Icon(Icons.chevron_left, size: 18),
                    label: const Text('上一句'),
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '第 ${_currentIndex + 1} / ${_effectiveCues.length} 句',
                    key: const ValueKey('shadowing_cue_progress'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    key: const ValueKey('shadowing_next_cue_btn'),
                    onPressed: _canGoNext && !_recording && !_assessing
                        ? () => unawaited(_switchToIndex(_currentIndex + 1))
                        : null,
                    icon: const Icon(Icons.chevron_right, size: 18),
                    iconAlignment: IconAlignment.end,
                    label: const Text('下一句'),
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_result != null && _result!.words.isNotEmpty)
                    _WordScoreHighlightText(words: _result!.words)
                  else
                    Text(
                      _currentCue.en.trim(),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                    ),
                  if (_currentCue.zh.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      _currentCue.zh.trim(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('shadowing_play_original_btn'),
                  onPressed: _recording
                      ? null
                      : (isReplaying
                            ? () => unawaited(_stopPreview())
                            : () => unawaited(_playOriginalClip())),
                  icon: Icon(
                    _replayMode == _ReplayMode.original
                        ? Icons.stop
                        : Icons.volume_up_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _replayMode == _ReplayMode.original ? '停止原声' : '听原声',
                  ),
                ),
                FilledButton.icon(
                  key: const ValueKey('shadowing_record_btn'),
                  style: _recording
                      ? FilledButton.styleFrom(
                          backgroundColor: colors.error,
                          foregroundColor: colors.onError,
                        )
                      : null,
                  onPressed: _assessing
                      ? null
                      : () => unawaited(_toggleRecording()),
                  icon: Icon(_recording ? Icons.stop : Icons.mic, size: 18),
                  label: Text(
                    _recording
                        ? '停止 (${(_recordingElapsed.inMilliseconds / 1000).toStringAsFixed(1)}s)'
                        : (hasClip ? '重新跟读' : '开始跟读'),
                  ),
                ),
              ],
            ),
            if (hasClip) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('shadowing_play_user_btn'),
                    onPressed: _recording
                        ? null
                        : () => unawaited(_playUserClip()),
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('听我的录音'),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('shadowing_compare_btn'),
                    onPressed: _recording
                        ? null
                        : () => unawaited(_playCompare()),
                    icon: const Icon(Icons.compare_arrows, size: 18),
                    label: Text(
                      _replayMode == _ReplayMode.compare
                          ? '连播对比中...'
                          : '原声→我的对比',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('shadowing_assess_btn'),
                onPressed: _assessing || _recording
                    ? null
                    : () => unawaited(_assessPronunciation()),
                icon: _assessing
                    ? SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onPrimary,
                        ),
                      )
                    : Icon(
                        scorer.isConfigured
                            ? Icons.auto_awesome
                            : Icons.key_outlined,
                        size: 18,
                      ),
                label: Text(
                  _assessing
                      ? '正在评分...'
                      : (scorer.isConfigured
                            ? 'AI 发音评分'
                            : '开启 AI 发音评分（BYOK 可选）'),
                ),
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 14),
              _PronunciationScoreCard(
                result: _result!,
                onSaveSentenceFavorite: widget.onSaveCueFavorite != null
                    ? () => widget.onSaveCueFavorite!(_currentCue)
                    : widget.onSaveSentenceFavorite,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WordScoreHighlightText extends StatelessWidget {
  const _WordScoreHighlightText({required this.words});

  final List<WordPronunciationScore> words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final w in words)
          Builder(
            builder: (_) {
              final isOmission = w.errorType == PronunciationErrorType.omission;
              final isInsertion =
                  w.errorType == PronunciationErrorType.insertion;
              final isBad =
                  w.errorType == PronunciationErrorType.mispronunciation ||
                  w.accuracyScore < 60;
              final isMid = !isBad && w.accuracyScore < 80;

              final Color fg;
              final Color bg;
              if (isOmission || isBad) {
                fg = colors.error;
                bg = colors.errorContainer.withValues(alpha: 0.65);
              } else if (isInsertion) {
                fg = colors.onSurfaceVariant;
                bg = colors.surfaceContainerHighest;
              } else if (isMid) {
                fg = Colors.orange.shade800;
                bg = Colors.orange.withValues(alpha: 0.14);
              } else {
                fg = Colors.green.shade800;
                bg = Colors.green.withValues(alpha: 0.14);
              }

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isInsertion ? '+${w.word}' : w.word,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                    fontStyle: isInsertion
                        ? FontStyle.italic
                        : FontStyle.normal,
                    decoration: isOmission
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _PronunciationScoreCard extends StatelessWidget {
  const _PronunciationScoreCard({
    required this.result,
    this.onSaveSentenceFavorite,
  });

  final PronunciationResult result;
  final VoidCallback? onSaveSentenceFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _ScoreMetric(label: '总分', value: result.overallScore, primary: true),
              _ScoreMetric(label: '准确度', value: result.accuracyScore),
              _ScoreMetric(label: '流利度', value: result.fluencyScore),
              _ScoreMetric(label: '完整度', value: result.completenessScore),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '绿色：发音准确 · 橙色：可更清晰 · 红色：读错/低分 · 删除线：漏读 · +词：多读',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (result.needsReview && onSaveSentenceFavorite != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '本句得分低于 70，建议收藏为难句加入后续复练',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onSaveSentenceFavorite,
                  child: const Text('收藏难句'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ScoreMetric extends StatelessWidget {
  const _ScoreMetric({
    required this.label,
    required this.value,
    this.primary = false,
  });

  final String label;
  final double value;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value.round().toString(),
            style: (primary
                    ? theme.textTheme.headlineSmall
                    : theme.textTheme.titleMedium)
                ?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: primary ? colors.primary : colors.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
