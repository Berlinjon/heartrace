import 'package:material_ui/material_ui.dart';

/// 听迹统一间距网格（4dp 基准，见 DESIGN.md §4）。
abstract final class HearTraceSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
}

/// 听迹统一圆角规范（4 档 + 进度条微圆角，见 DESIGN.md §4）。
abstract final class HearTraceRadii {
  static const double xs = 2;
  static const double sm = 6;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

/// 听迹动效时长规范（支持系统 Reduced Motion 自动降级，见 system.md §5.4）。
abstract final class HearTraceDurations {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration scroll = Duration(milliseconds: 240);
  static const Duration scrollRefine = Duration(milliseconds: 180);

  /// 当系统开启减弱动态效果时返回 [Duration.zero]。
  static Duration of(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;
}

/// 高频交互控件最小触控热区（WCAG 2.5.5 / Hallmark Floor）。
const double kHearTraceMinTouchTarget = 48.0;

/// 听迹自定义语义扩展色（浅色 & 深色全实色标定，杜绝双层半透明对比度衰减）。
@immutable
class HearTraceColors extends ThemeExtension<HearTraceColors> {
  const HearTraceColors({
    required this.activeCueSurface,
    required this.activeCueBorder,
    required this.activeCueText,
    required this.activeCueSecondary,
    required this.activeCueUpcomingText,
    required this.activeWordText,
    required this.activeWordBackground,
    required this.clozeBlankText,
    required this.clozeBlankBackground,
    required this.inactiveCueEn,
    required this.inactiveCueZh,
    required this.inactiveCueIcon,
    required this.cueActionSurface,
    required this.cueActionForeground,
    required this.cueActionHighlightSurface,
    required this.cueActionHighlightForeground,
    required this.cueActionBorder,
    required this.blindCardSurface,
    required this.blindCardBorder,
    required this.blindCardText,
    required this.blindCardSecondary,
    required this.blindCardHint,
    required this.successForeground,
    required this.successContainer,
    required this.warningForeground,
    required this.warningContainer,
  });

  final Color activeCueSurface;
  final Color activeCueBorder;
  final Color activeCueText;
  final Color activeCueSecondary;
  final Color activeCueUpcomingText;
  final Color activeWordText;
  final Color activeWordBackground;
  final Color clozeBlankText;
  final Color clozeBlankBackground;
  final Color inactiveCueEn;
  final Color inactiveCueZh;
  final Color inactiveCueIcon;
  final Color cueActionSurface;
  final Color cueActionForeground;
  final Color cueActionHighlightSurface;
  final Color cueActionHighlightForeground;
  final Color cueActionBorder;
  final Color blindCardSurface;
  final Color blindCardBorder;
  final Color blindCardText;
  final Color blindCardSecondary;
  final Color blindCardHint;
  final Color successForeground;
  final Color successContainer;
  final Color warningForeground;
  final Color warningContainer;

  /// 浅色模式实色语义令牌（所有正文/字幕组合均实测 ≥5.2:1）。
  static const HearTraceColors light = HearTraceColors(
    activeCueSurface: Color(0xFFE5F2EE),
    activeCueBorder: Color(0xFFB8D6CD),
    activeCueText: Color(0xFF112823),
    activeCueSecondary: Color(0xFF2F4C46),
    activeCueUpcomingText: Color(0xFF3A5750),
    activeWordText: Color(0xFF145345),
    activeWordBackground: Color(0xFFC3E5DB),
    clozeBlankText: Color(0xFF145345),
    clozeBlankBackground: Color(0xFFCCE9E0),
    inactiveCueEn: Color(0xFF232C2A),
    inactiveCueZh: Color(0xFF465350),
    inactiveCueIcon: Color(0xFF53625E),
    cueActionSurface: Color(0xFFF7FAF9),
    cueActionForeground: Color(0xFF1C3530),
    cueActionHighlightSurface: Color(0xFFFFFFFF),
    cueActionHighlightForeground: Color(0xFF1D5E50),
    cueActionBorder: Color(0xFFBDD6CE),
    blindCardSurface: Color(0xFFEDF5F2),
    blindCardBorder: Color(0xFFB8D5CC),
    blindCardText: Color(0xFF112823),
    blindCardSecondary: Color(0xFF354F49),
    blindCardHint: Color(0xFF3D5852),
    successForeground: Color(0xFF1B6B46),
    successContainer: Color(0xFFE3F4EB),
    warningForeground: Color(0xFF9A5200),
    warningContainer: Color(0xFFFFF0DB),
  );

  /// 深色模式实色语义令牌（Linear 阶梯炭灰结构 + 青黛强调，所有正文/字幕实测 ≥7.1:1）。
  static const HearTraceColors dark = HearTraceColors(
    activeCueSurface: Color(0xFF162B26),
    activeCueBorder: Color(0xFF274A41),
    activeCueText: Color(0xFFE8F5F1),
    activeCueSecondary: Color(0xFFB2CBC4),
    activeCueUpcomingText: Color(0xFF9BBAB2),
    activeWordText: Color(0xFFA4F0DC),
    activeWordBackground: Color(0xFF1E463D),
    clozeBlankText: Color(0xFFA4F0DC),
    clozeBlankBackground: Color(0xFF1E463D),
    inactiveCueEn: Color(0xFFCDD6D4),
    inactiveCueZh: Color(0xFF9AA8A5),
    inactiveCueIcon: Color(0xFF8B9B97),
    cueActionSurface: Color(0xFF1F3631),
    cueActionForeground: Color(0xFFD9EAE5),
    cueActionHighlightSurface: Color(0xFF1C3F37),
    cueActionHighlightForeground: Color(0xFF8FE2CD),
    cueActionBorder: Color(0xFF32584F),
    blindCardSurface: Color(0xFF162522),
    blindCardBorder: Color(0xFF2A4841),
    blindCardText: Color(0xFFE8F5F1),
    blindCardSecondary: Color(0xFFAEC8C1),
    blindCardHint: Color(0xFF9BB7B0),
    successForeground: Color(0xFF7AD9A8),
    successContainer: Color(0xFF143828),
    warningForeground: Color(0xFFFFB866),
    warningContainer: Color(0xFF3D260A),
  );

  /// 安全读取扩展色；若测试中直接挂载默认 `MaterialApp`，自动按亮度兜底。
  static HearTraceColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<HearTraceColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  HearTraceColors copyWith({
    Color? activeCueSurface,
    Color? activeCueBorder,
    Color? activeCueText,
    Color? activeCueSecondary,
    Color? activeCueUpcomingText,
    Color? activeWordText,
    Color? activeWordBackground,
    Color? clozeBlankText,
    Color? clozeBlankBackground,
    Color? inactiveCueEn,
    Color? inactiveCueZh,
    Color? inactiveCueIcon,
    Color? cueActionSurface,
    Color? cueActionForeground,
    Color? cueActionHighlightSurface,
    Color? cueActionHighlightForeground,
    Color? cueActionBorder,
    Color? blindCardSurface,
    Color? blindCardBorder,
    Color? blindCardText,
    Color? blindCardSecondary,
    Color? blindCardHint,
    Color? successForeground,
    Color? successContainer,
    Color? warningForeground,
    Color? warningContainer,
  }) {
    return HearTraceColors(
      activeCueSurface: activeCueSurface ?? this.activeCueSurface,
      activeCueBorder: activeCueBorder ?? this.activeCueBorder,
      activeCueText: activeCueText ?? this.activeCueText,
      activeCueSecondary: activeCueSecondary ?? this.activeCueSecondary,
      activeCueUpcomingText:
          activeCueUpcomingText ?? this.activeCueUpcomingText,
      activeWordText: activeWordText ?? this.activeWordText,
      activeWordBackground: activeWordBackground ?? this.activeWordBackground,
      clozeBlankText: clozeBlankText ?? this.clozeBlankText,
      clozeBlankBackground: clozeBlankBackground ?? this.clozeBlankBackground,
      inactiveCueEn: inactiveCueEn ?? this.inactiveCueEn,
      inactiveCueZh: inactiveCueZh ?? this.inactiveCueZh,
      inactiveCueIcon: inactiveCueIcon ?? this.inactiveCueIcon,
      cueActionSurface: cueActionSurface ?? this.cueActionSurface,
      cueActionForeground: cueActionForeground ?? this.cueActionForeground,
      cueActionHighlightSurface:
          cueActionHighlightSurface ?? this.cueActionHighlightSurface,
      cueActionHighlightForeground:
          cueActionHighlightForeground ?? this.cueActionHighlightForeground,
      cueActionBorder: cueActionBorder ?? this.cueActionBorder,
      blindCardSurface: blindCardSurface ?? this.blindCardSurface,
      blindCardBorder: blindCardBorder ?? this.blindCardBorder,
      blindCardText: blindCardText ?? this.blindCardText,
      blindCardSecondary: blindCardSecondary ?? this.blindCardSecondary,
      blindCardHint: blindCardHint ?? this.blindCardHint,
      successForeground: successForeground ?? this.successForeground,
      successContainer: successContainer ?? this.successContainer,
      warningForeground: warningForeground ?? this.warningForeground,
      warningContainer: warningContainer ?? this.warningContainer,
    );
  }

  @override
  HearTraceColors lerp(ThemeExtension<HearTraceColors>? other, double t) {
    if (other is! HearTraceColors) return this;
    return HearTraceColors(
      activeCueSurface: Color.lerp(activeCueSurface, other.activeCueSurface, t)!,
      activeCueBorder: Color.lerp(activeCueBorder, other.activeCueBorder, t)!,
      activeCueText: Color.lerp(activeCueText, other.activeCueText, t)!,
      activeCueSecondary:
          Color.lerp(activeCueSecondary, other.activeCueSecondary, t)!,
      activeCueUpcomingText:
          Color.lerp(activeCueUpcomingText, other.activeCueUpcomingText, t)!,
      activeWordText: Color.lerp(activeWordText, other.activeWordText, t)!,
      activeWordBackground:
          Color.lerp(activeWordBackground, other.activeWordBackground, t)!,
      clozeBlankText: Color.lerp(clozeBlankText, other.clozeBlankText, t)!,
      clozeBlankBackground:
          Color.lerp(clozeBlankBackground, other.clozeBlankBackground, t)!,
      inactiveCueEn: Color.lerp(inactiveCueEn, other.inactiveCueEn, t)!,
      inactiveCueZh: Color.lerp(inactiveCueZh, other.inactiveCueZh, t)!,
      inactiveCueIcon: Color.lerp(inactiveCueIcon, other.inactiveCueIcon, t)!,
      cueActionSurface: Color.lerp(cueActionSurface, other.cueActionSurface, t)!,
      cueActionForeground:
          Color.lerp(cueActionForeground, other.cueActionForeground, t)!,
      cueActionHighlightSurface: Color.lerp(
        cueActionHighlightSurface,
        other.cueActionHighlightSurface,
        t,
      )!,
      cueActionHighlightForeground: Color.lerp(
        cueActionHighlightForeground,
        other.cueActionHighlightForeground,
        t,
      )!,
      cueActionBorder: Color.lerp(cueActionBorder, other.cueActionBorder, t)!,
      blindCardSurface: Color.lerp(blindCardSurface, other.blindCardSurface, t)!,
      blindCardBorder: Color.lerp(blindCardBorder, other.blindCardBorder, t)!,
      blindCardText: Color.lerp(blindCardText, other.blindCardText, t)!,
      blindCardSecondary:
          Color.lerp(blindCardSecondary, other.blindCardSecondary, t)!,
      blindCardHint: Color.lerp(blindCardHint, other.blindCardHint, t)!,
      successForeground:
          Color.lerp(successForeground, other.successForeground, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      warningForeground:
          Color.lerp(warningForeground, other.warningForeground, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
    );
  }
}

/// 听迹唯一主题定义（见仓库根目录 DESIGN.md）。
abstract final class HearTraceTheme {
  /// 听迹品牌基准色（青黛绿）。
  static const Color brandSeed = Color(0xFF2E7D6B);

  static const ColorScheme lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF246A5B),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD9EDE7),
    onPrimaryContainer: Color(0xFF0E332B),
    secondary: Color(0xFF4A635D),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFE4ECE9),
    onSecondaryContainer: Color(0xFF1E302C),
    tertiary: Color(0xFF8C4A1C),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFF8E3D2),
    onTertiaryContainer: Color(0xFF331705),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF410002),
    surface: Color(0xFFFAFAFA),
    onSurface: Color(0xFF141918),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF3F5F4),
    surfaceContainer: Color(0xFFEBEEED),
    surfaceContainerHigh: Color(0xFFE2E7E5),
    surfaceContainerHighest: Color(0xFFD8DFDC),
    onSurfaceVariant: Color(0xFF465350),
    outline: Color(0xFF63726E),
    outlineVariant: Color(0xFFD4DDD9),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF232B29),
    onInverseSurface: Color(0xFFEFF4F2),
    inversePrimary: Color(0xFF63C2AC),
  );

  static const ColorScheme darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF63C2AC),
    onPrimary: Color(0xFF07211B),
    primaryContainer: Color(0xFF193A33),
    onPrimaryContainer: Color(0xFFD6F3EB),
    secondary: Color(0xFFA7C2BB),
    onSecondary: Color(0xFF132622),
    secondaryContainer: Color(0xFF24302E),
    onSecondaryContainer: Color(0xFFD3E2DE),
    tertiary: Color(0xFFE3A775),
    onTertiary: Color(0xFF331705),
    tertiaryContainer: Color(0xFF472B17),
    onTertiaryContainer: Color(0xFFFDE5D1),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF0E1111),
    onSurface: Color(0xFFF0F4F3),
    surfaceContainerLowest: Color(0xFF090B0B),
    surfaceContainerLow: Color(0xFF151919),
    surfaceContainer: Color(0xFF1B2020),
    surfaceContainerHigh: Color(0xFF222828),
    surfaceContainerHighest: Color(0xFF2A3130),
    onSurfaceVariant: Color(0xFF9AA8A5),
    outline: Color(0xFF7B8A86),
    outlineVariant: Color(0xFF2A3231),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFE4EAE8),
    onInverseSurface: Color(0xFF19201F),
    inversePrimary: Color(0xFF246A5B),
  );

  static ThemeData light() => _build(lightColorScheme, HearTraceColors.light);

  static ThemeData dark() => _build(darkColorScheme, HearTraceColors.dark);

  static TextTheme _buildTextTheme(ColorScheme scheme) {
    return TextTheme(
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: -0.3,
        color: scheme.onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.30,
        letterSpacing: -0.2,
        color: scheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        letterSpacing: -0.1,
        color: scheme.onSurface,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: scheme.onSurface,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: scheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.40,
        color: scheme.onSurface,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.30,
        color: scheme.onSurface,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.30,
        color: scheme.onSurface,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 1.25,
        letterSpacing: 0.1,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  static WidgetStateProperty<BorderSide?> _focusRingSide(
    ColorScheme scheme, {
    BorderSide? fallback,
  }) {
    return WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) {
        return BorderSide(color: scheme.primary, width: 2);
      }
      return fallback;
    });
  }

  static ThemeData _build(ColorScheme scheme, HearTraceColors extra) {
    final textTheme = _buildTextTheme(scheme);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      focusColor: scheme.primary.withValues(alpha: 0.16),
      extensions: [extra],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleMedium,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearTraceRadii.md),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(HearTraceRadii.lg),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.primaryContainer,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearTraceRadii.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearTraceRadii.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearTraceRadii.md),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.padded,
          side: _focusRingSide(scheme),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.padded,
          side: _focusRingSide(
            scheme,
            fallback: BorderSide(color: scheme.outline),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.padded,
          side: _focusRingSide(scheme),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.padded,
          minimumSize: const WidgetStatePropertyAll(
            Size(kHearTraceMinTouchTarget, kHearTraceMinTouchTarget),
          ),
          side: _focusRingSide(scheme),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearTraceRadii.pill),
        ),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          tapTargetSize: MaterialTapTargetSize.padded,
          side: _focusRingSide(
            scheme,
            fallback: BorderSide(color: scheme.outlineVariant),
          ),
        ),
      ),
    );
  }
}
