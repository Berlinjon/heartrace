import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/app/app_theme.dart';
import 'package:heartrace/core/audio/audio_models.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/player/player_page.dart';
import 'package:heartrace/features/player/player_providers.dart';
import 'package:heartrace/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_audio_engine.dart';

double _relativeLuminance(Color c) {
  double linearize(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * linearize(c.r) +
      0.7152 * linearize(c.g) +
      0.0722 * linearize(c.b);
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  const track = PlaybackTrack(
    mediaId: 900,
    title: 'Intensive Listening Design Verification',
    filePath: '/tmp/design_verify.mp3',
    cueCount: 3,
  );

  const cues = [
    TimedSubtitle(
      idx: 0,
      startMs: 1000,
      endMs: 6000,
      en: 'Careful intensive listening trains your ear to catch every linked sound naturally.',
      zh: '认真的精听训练能够让你的耳朵自然捕捉每一个连读发音细节。',
    ),
    TimedSubtitle(
      idx: 1,
      startMs: 6000,
      endMs: 11000,
      en: 'Repetition turns unfamiliar phrases into effortless comprehension over time.',
      zh: '反复回听会让原本陌生的表达逐渐变成轻松自然的理解。',
    ),
    TimedSubtitle(
      idx: 2,
      startMs: 11000,
      endMs: 16000,
      en: 'Pause, shadow aloud, and compare your rhythm with the native speaker.',
      zh: '暂停、大声跟读，并将自己的节奏与母语者进行对照。',
    ),
  ];

  group('HearTraceTheme WCAG 2.1 对比度底线（浅色 & 深色）', () {
    for (final entry in [
      ('Light', HearTraceTheme.lightColorScheme, HearTraceColors.light),
      ('Dark', HearTraceTheme.darkColorScheme, HearTraceColors.dark),
    ]) {
      test('${entry.$1} 模式所有正文、字幕与盲听色对对比度 ≥4.5:1，图标与边框 ≥3.0:1', () {
        final scheme = entry.$2;
        final extra = entry.$3;

        final textPairs = <(String, Color, Color)>[
          ('onSurface / surface', scheme.onSurface, scheme.surface),
          (
            'onSurfaceVariant / surface',
            scheme.onSurfaceVariant,
            scheme.surface,
          ),
          ('onPrimary / primary', scheme.onPrimary, scheme.primary),
          (
            'onPrimaryContainer / primaryContainer',
            scheme.onPrimaryContainer,
            scheme.primaryContainer,
          ),
          (
            'onSecondaryContainer / secondaryContainer',
            scheme.onSecondaryContainer,
            scheme.secondaryContainer,
          ),
          (
            'activeCueText / activeCueSurface',
            extra.activeCueText,
            extra.activeCueSurface,
          ),
          (
            'activeCueSecondary / activeCueSurface',
            extra.activeCueSecondary,
            extra.activeCueSurface,
          ),
          (
            'activeCueUpcomingText / activeCueSurface',
            extra.activeCueUpcomingText,
            extra.activeCueSurface,
          ),
          (
            'activeWordText / activeWordBackground',
            extra.activeWordText,
            extra.activeWordBackground,
          ),
          (
            'clozeBlankText / clozeBlankBackground',
            extra.clozeBlankText,
            extra.clozeBlankBackground,
          ),
          ('inactiveCueEn / surface', extra.inactiveCueEn, scheme.surface),
          ('inactiveCueZh / surface', extra.inactiveCueZh, scheme.surface),
          (
            'cueActionForeground / cueActionSurface',
            extra.cueActionForeground,
            extra.cueActionSurface,
          ),
          (
            'cueActionHighlightForeground / cueActionHighlightSurface',
            extra.cueActionHighlightForeground,
            extra.cueActionHighlightSurface,
          ),
          (
            'blindCardText / blindCardSurface',
            extra.blindCardText,
            extra.blindCardSurface,
          ),
          (
            'blindCardSecondary / blindCardSurface',
            extra.blindCardSecondary,
            extra.blindCardSurface,
          ),
          (
            'blindCardHint / blindCardSurface',
            extra.blindCardHint,
            extra.blindCardSurface,
          ),
          (
            'successForeground / successContainer',
            extra.successForeground,
            extra.successContainer,
          ),
          (
            'warningForeground / warningContainer',
            extra.warningForeground,
            extra.warningContainer,
          ),
        ];

        for (final (label, fg, bg) in textPairs) {
          final ratio = _contrastRatio(fg, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '${entry.$1} $label contrast was ${ratio.toStringAsFixed(2)}:1',
          );
        }

        final uiPairs = <(String, Color, Color)>[
          ('inactiveCueIcon / surface', extra.inactiveCueIcon, scheme.surface),
          ('outline / surface', scheme.outline, scheme.surface),
        ];
        for (final (label, fg, bg) in uiPairs) {
          final ratio = _contrastRatio(fg, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason: '${entry.$1} $label contrast was ${ratio.toStringAsFixed(2)}:1',
          );
        }
      });
    }
  });

  testWidgets('当前句逐词高亮全程锁定统一字重，避免词宽变化导致折行跳动', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(900).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(900)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: MaterialApp(
          theme: HearTraceTheme.light(),
          home: const PlayerPage(initialTrack: track),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 播放到第 0 句中段（约第 5 个词）
    engine.emitPosition(const Duration(milliseconds: 3000));
    await tester.pumpAndSettle();

    final cue0Finder = find.byKey(const ValueKey('subtitle_cue_0'));
    final richTexts = tester
        .widgetList<RichText>(
          find.descendant(of: cue0Finder, matching: find.byType(RichText)),
        )
        .where((rt) => rt.text.toPlainText().contains('intensive'))
        .toList();
    expect(richTexts, isNotEmpty);

    final wordSpans = <TextSpan>[];
    void collectLeafSpans(InlineSpan span) {
      if (span is TextSpan) {
        if ((span.text ?? '').trim().isNotEmpty && span.style != null) {
          wordSpans.add(span);
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          collectLeafSpans(child);
        }
      }
    }

    collectLeafSpans(richTexts.first.text);
    expect(wordSpans, isNotEmpty);

    for (final span in wordSpans) {
      expect(
        span.style?.fontWeight,
        FontWeight.w600,
        reason: 'Word "${span.text}" changed fontWeight and may jitter wrap',
      );
    }
  });

  testWidgets('胶囊操作栏、非激活行按钮与盲听按钮触控热区全部 ≥48×48dp', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(900).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(900)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: MaterialApp(
          theme: HearTraceTheme.light(),
          home: const PlayerPage(initialTrack: track),
        ),
      ),
    );
    await tester.pumpAndSettle();

    engine.emitPosition(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();

    for (final key in const [
      ValueKey('shadowing_btn_0'),
      ValueKey('fav_word_0'),
      ValueKey('fav_star_0'),
      ValueKey('fav_word_1'),
      ValueKey('fav_star_1'),
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.width, greaterThanOrEqualTo(48.0), reason: '$key width < 48');
      expect(
        size.height,
        greaterThanOrEqualTo(48.0),
        reason: '$key height < 48',
      );
    }

    await tester.tap(find.text('盲听'));
    await tester.pumpAndSettle();

    final peekSize = tester.getSize(find.byKey(const ValueKey('blind_peek_btn')));
    expect(peekSize.width, greaterThanOrEqualTo(48.0));
    expect(peekSize.height, greaterThanOrEqualTo(48.0));
  });

  testWidgets('360dp 宽 + 1.3× 字体放大下播放器与盲听页无溢出且偷看按钮位置不跳动', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    final settingsStorage = InMemoryAppSettingsStorage(
      const AppSettings(subtitleFontSize: SubtitleFontSize.large),
    );
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          appSettingsStorageProvider.overrideWithValue(settingsStorage),
          mediaSubtitlesProvider(900).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(900)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: MaterialApp(
          theme: HearTraceTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const PlayerPage(initialTrack: track),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 激活第 0 句并开启单句循环，验证无 RenderFlex overflow
    engine.emitPosition(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('单句循环'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 切换到盲听模式
    await tester.tap(find.text('盲听'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final peekBtnFinder = find.byKey(const ValueKey('blind_peek_btn'));
    final rectBefore = tester.getRect(peekBtnFinder);
    expect(rectBefore.bottom, lessThanOrEqualTo(740.0));
    expect(rectBefore.left, greaterThanOrEqualTo(0.0));
    expect(rectBefore.right, lessThanOrEqualTo(360.0));

    // 按住偷看当前句：卡片展开时下方按钮位置不跳动且完全可达
    final gesture = await tester.startGesture(rectBefore.center);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('blind_peek_card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final rectDuring = tester.getRect(peekBtnFinder);
    expect(rectDuring.top, closeTo(rectBefore.top, 0.5));
    expect(rectDuring.bottom, lessThanOrEqualTo(740.0));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('blind_peek_card')), findsNothing);
  });

  testWidgets('系统开启 Reduced Motion 时播放器动效自动降级为 Duration.zero', (tester) async {
    final engine = FakeAudioEngine(trackDuration: const Duration(seconds: 60));
    final storage = InMemoryPlaybackStorage();
    addTearDown(engine.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioEngineProvider.overrideWithValue(engine),
          playbackStorageProvider.overrideWithValue(storage),
          mediaSubtitlesProvider(900).overrideWith((ref) async => cues),
          favoritedSentenceStartMsProvider(900)
              .overrideWith((ref) => Stream.value(const {})),
        ],
        child: MaterialApp(
          theme: HearTraceTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const PlayerPage(initialTrack: track),
        ),
      ),
    );
    await tester.pumpAndSettle();

    engine.emitPosition(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();

    final cue0Finder = find.byKey(const ValueKey('subtitle_cue_0'));
    final indicator = tester.widget<AnimatedContainer>(
      find.descendant(of: cue0Finder, matching: find.byType(AnimatedContainer)),
    );
    expect(indicator.duration, Duration.zero);
  });
}
