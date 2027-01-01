# DESIGN.md — 听迹（HearTrace）设计规范

> **定位**：听迹（HearTrace）的视觉与组件实现规范，将 [.interface-design/system.md](.interface-design/system.md) 中的设计决定直接翻译为 Flutter `ThemeData` / `ColorScheme` / `ThemeExtension` 唯一代码实现（`lib/app/app_theme.dart`）。
> **主参考选型（二选一）**：**Linear**（参考 `VoltAgent/awesome-design-md` 之 `design-md/linear.app/DESIGN.md` 结构与数值克制逻辑，**不与 Spotify 混搭**，**不借 Linear 品牌色或视觉识别**）。

---

## 1. 为什么选择 Linear 而非 Spotify

在 Awesome Design MD 的 **Spotify** 与 **Linear** 两份参考中，听迹明确选定 **Linear** 作为唯一主参考：

1. **产品本质匹配（精听阅读工具 vs 娱乐封面播放器）**：
   - Spotify 围绕专辑封面与深色流媒体氛围构建，大量依赖纯黑茧房、重投影（`0 8px 24px rgba(0,0,0,0.5)`）、高饱和霓虹绿（`#1ed760`）以及全大写宽字距按钮。
   - 听迹的核心界面是**无封面、长时专注的双语字幕阅读 + 高频精密精听控制**（单句循环、AB 复读、盲听偷看、逐词高亮、跟读评分），用户常常在浅色或深色模式下连续精听 30–60 分钟。
2. **结构借鉴边界（只借数值与层级，不借品牌识别）**：
   - **借用的数值结构**：阶梯中性表面（`surface` → `surfaceContainerLow` → `surfaceContainer` → `surfaceContainerHigh`）、`1dp` 细描边（hairline border）替代厚重阴影、多级高对比中性墨色、克制单主色仅用于功能态与焦点环、`400–600` 稳重字重与 `1.40–1.50` 舒适阅读行高。
   - **不借用的品牌识别**：保留听迹自有青黛绿品牌基因（`#2E7D6B`，经 WCAG AA 对比度标定为浅色 `#246A5B` / 深色 `#63C2AC`），不使用 Linear 的薰衣草紫（`#5e6ad2`）、不照搬营销页超大字号，并完整支持浅色与深色双模式同等体验。

---

## 2. 色彩系统（Flutter `ColorScheme` + `HearTraceColors`）

代码唯一定义处：`lib/app/app_theme.dart`。所有页面严禁硬编码 `Color(...)` 或 `Colors.*` 字面量，严禁在文本上叠低透明度（`alpha < 1.0`）造成对比度失控。

### 2.1 核心 `ColorScheme`（浅色 & 深色）

| Flutter `ColorScheme` 角色 | 浅色 Hex | 深色 Hex | 用途 |
|---|---|---|---|
| `primary` | `#246A5B` | `#63C2AC` | 主播放键、当前句左指示条、当前词强调、激活焦点环 |
| `onPrimary` | `#FFFFFF` | `#07211B` | `primary` 按钮上的图标与文字 |
| `primaryContainer` | `#D9EDE7` | `#193A33` | 选中态容器、主强调浅底 |
| `onPrimaryContainer` | `#0E332B` | `#D6F3EB` | `primaryContainer` 内的文字与图标 |
| `secondary` | `#4A635D` | `#A7C2BB` | 次级交互与辅助状态 |
| `onSecondary` | `#FFFFFF` | `#132622` | `secondary` 上的文字与图标 |
| `secondaryContainer` | `#E4ECE9` | `#24302E` | 次级胶囊/横幅/盲听未激活按钮底色 |
| `onSecondaryContainer` | `#1E302C` | `#D3E2DE` | `secondaryContainer` 内前景 |
| `tertiary` | `#8C4A1C` | `#E3A775` | 挖空已揭晓词、时间轴收藏/A 点标记 |
| `onTertiary` | `#FFFFFF` | `#331705` | `tertiary` 上前景 |
| `tertiaryContainer` | `#F8E3D2` | `#472B17` | 三级强调容器（如高阶素材徽章） |
| `onTertiaryContainer` | `#331705` | `#FDE5D1` | `tertiaryContainer` 内前景 |
| `error` | `#BA1A1A` | `#FFB4AB` | 错误提示、录音中停止键、低分/漏读 |
| `onError` | `#FFFFFF` | `#690005` | `error` 上前景 |
| `errorContainer` | `#FFDAD6` | `#93000A` | 错误横幅与错误词底色 |
| `onErrorContainer` | `#410002` | `#FFDAD6` | `errorContainer` 内前景 |
| `surface` | `#FAFAFA` | `#0E1111` | 页面主画布（Linear 式低眩光中性底） |
| `surfaceContainerLowest` | `#FFFFFF` | `#090B0B` | 极浅/极深底层 |
| `surfaceContainerLow` | `#F3F5F4` | `#151919` | Surface 1：常规卡片、弹窗句卡 |
| `surfaceContainer` | `#EBEEED` | `#1B2020` | Surface 2：次级面板、导航栏 |
| `surfaceContainerHigh` | `#E2E7E5` | `#222828` | Surface 3：迷你播放条、底部浮层 |
| `surfaceContainerHighest` | `#D8DFDC` | `#2A3130` | Surface 4：进度轨道底色、禁用态底色 |
| `onSurface` | `#141918` | `#F0F4F3` | 主正文与主标题墨色 |
| `onSurfaceVariant` | `#465350` | `#9AA8A5` | 次要正文、非激活中文字幕、辅助说明 |
| `outline` | `#63726E` | `#7B8A86` | 输入框边框、焦点外框、可交互边界 |
| `outlineVariant` | `#D4DDD9` | `#2A3231` | `1dp` Hairline 分割线与卡片细描边 |

### 2.2 语义扩展色（`HearTraceColors` `ThemeExtension`）

用于播放器逐词同步、非激活句、胶囊操作栏、盲听偷看卡及发音/听写评分，**全部采用实色标定，无双层透明度叠加**：

| 令牌字段 | 浅色 Hex | 深色 Hex | 用途 |
|---|---|---|---|
| `activeCueSurface` | `#E5F2EE` | `#162B26` | 当前播放句卡片底色 |
| `activeCueBorder` | `#B8D6CD` | `#274A41` | 当前播放句 `1dp` 细描边 |
| `activeCueText` | `#112823` | `#E8F5F1` | 当前句英文（已读 / 主文） |
| `activeCueSecondary` | `#2F4C46` | `#B2CBC4` | 当前句中文译文 |
| `activeCueUpcomingText` | `#3A5750` | `#9BBAB2` | 当前句未读英文词（替代原 `0.58` alpha） |
| `activeWordText` | `#145345` | `#A4F0DC` | 当前朗读词前景 |
| `activeWordBackground` | `#C3E5DB` | `#1E463D` | 当前朗读词背景高亮 |
| `clozeBlankText` | `#145345` | `#A4F0DC` | 挖空待揭晓词前景 |
| `clozeBlankBackground` | `#CCE9E0` | `#1E463D` | 挖空待揭晓词底色 |
| `inactiveCueEn` | `#232C2A` | `#CDD6D4` | 非激活句英文字幕 |
| `inactiveCueZh` | `#465350` | `#9AA8A5` | 非激活句中文字幕 |
| `inactiveCueIcon` | `#53625E` | `#8B9B97` | 非激活句右侧操作图标 |
| `cueActionSurface` | `#F7FAF9` | `#1F3631` | 当前句胶囊操作键常规底色 |
| `cueActionForeground` | `#1C3530` | `#D9EAE5` | 当前句胶囊操作键常规前景 |
| `cueActionHighlightSurface` | `#FFFFFF` | `#1C3F37` | 当前句高亮胶囊（跟读/听写/已收藏）底色 |
| `cueActionHighlightForeground` | `#1D5E50` | `#8FE2CD` | 当前句高亮胶囊前景 |
| `cueActionBorder` | `#BDD6CE` | `#32584F` | 当前句胶囊 `1dp` 边框 |
| `blindCardSurface` | `#EDF5F2` | `#162522` | 盲听偷看卡实色底面 |
| `blindCardBorder` | `#B8D5CC` | `#2A4841` | 盲听偷看卡 `1dp` 边框 |
| `blindCardText` | `#112823` | `#E8F5F1` | 盲听偷看卡英文主文 |
| `blindCardSecondary` | `#354F49` | `#AEC8C1` | 盲听偷看卡中文译文 |
| `blindCardHint` | `#3D5852` | `#9BB7B0` | 盲听偷看卡底部提示文案 |
| `successForeground` | `#1B6B46` | `#7AD9A8` | 发音准确 / 听写正确前景 |
| `successContainer` | `#E3F4EB` | `#143828` | 发音准确 / 听写正确底色 |
| `warningForeground` | `#9A5200` | `#FFB866` | 发音可更清晰前景 |
| `warningContainer` | `#FFF0DB` | `#3D260A` | 发音可更清晰底色 |

### 2.3 WCAG 2.1 实测对比度表（全部 ≥4.5:1 / UI ≥3:1）

| 场景组合 | 浅色对比度 | 深色对比度 | 标准 |
|---|---|---|---|
| 主正文 `onSurface / surface` | **17.02:1** | **17.11:1** | ≥4.5:1 |
| 非激活英文字幕 `inactiveCueEn / surface` | **13.73:1** | **12.80:1** | ≥4.5:1 |
| 非激活中文字幕 `inactiveCueZh / surface` | **7.70:1** | **7.70:1** | ≥4.5:1 |
| 非激活行图标 `inactiveCueIcon / surface` | **6.14:1** | **6.53:1** | ≥3.0:1 |
| 当前句已读词 `activeCueText / activeCueSurface` | **13.51:1** | **13.33:1** | ≥4.5:1 |
| 当前句未读词 `activeCueUpcomingText / activeCueSurface` | **6.87:1** | **7.15:1** | ≥4.5:1 |
| 当前句中文 `activeCueSecondary / activeCueSurface` | **8.14:1** | **8.69:1** | ≥4.5:1 |
| 当前朗读词 `activeWordText / activeWordBackground` | **6.61:1** | **8.04:1** | ≥4.5:1 |
| 胶囊常规键 `cueActionForeground / cueActionSurface` | **12.49:1** | **10.34:1** | ≥4.5:1 |
| 胶囊高亮键 `cueActionHighlightForeground / cueActionHighlightSurface` | **7.58:1** | **7.67:1** | ≥4.5:1 |
| 盲听偷看英文 `blindCardText / blindCardSurface` | **14.02:1** | **14.19:1** | ≥4.5:1 |
| 盲听偷看中文 `blindCardSecondary / blindCardSurface` | **8.01:1** | **8.95:1** | ≥4.5:1 |
| 盲听偷看提示 `blindCardHint / blindCardSurface` | **6.97:1** | **7.41:1** | ≥4.5:1 |
| 发音准确 `successForeground / successContainer` | **5.68:1** | **7.58:1** | ≥4.5:1 |
| 发音可更清晰 `warningForeground / warningContainer` | **5.23:1** | **8.31:1** | ≥4.5:1 |
| 主色按钮 `onPrimary / primary` | **6.39:1** | **7.92:1** | ≥4.5:1 |
| 边界描边 `outline / surface` | **4.83:1** | **5.26:1** | ≥3.0:1 |

---

## 3. 字阶与排版（Flutter `TextTheme`）

在 `HearTraceTheme` 中统一配置 `TextTheme`，保留系统无衬线字体族（iOS SF Pro / PingFang SC，Android Roboto / Noto Sans CJK）以零包体增量保证中英混排可读性：

| 槽位 | 字号 | 字重 | 行高 | 字距 | 用途 |
|---|---|---|---|---|---|
| `headlineSmall` | `24sp` | `w700` | `1.20` | `-0.3` | 发音总分等大数值 |
| `titleLarge` | `22sp` | `w600` | `1.30` | `-0.2` | 盲听 / 无字幕主标题 |
| `titleMedium` | `16sp` | `w600` | `1.35` | `-0.1` | 弹窗标题、AppBar 标题、词头 |
| `titleSmall` | `14sp` | `w600` | `1.35` | `0` | 卡片标题、分组副标题、统计值 |
| `bodyLarge` | `16sp` | `w400` | `1.45` | `0` | 英文字幕基准、难句主文 |
| `bodyMedium` | `14sp` | `w400` | `1.40` | `0` | 中文字幕基准、常规正文 |
| `bodySmall` | `12sp` | `w400` | `1.45` | `0` | 说明文案、时间戳、例句 |
| `labelLarge` | `14sp` | `w600` | `1.30` | `0` | 按钮文字、页面分节眉标 |
| `labelMedium` | `12sp` | `w500` | `1.30` | `0` | 状态横幅、紧凑计数 |
| `labelSmall` | `11sp` | `w500` | `1.25` | `0.1` | 胶囊操作文字、微徽章 |

- **字幕三档缩放**：`SubtitleFontSize`（`0.875 / 1.0 / 1.1875`）同步覆盖 `SubtitleSyncView` 与 `_BlindListeningView` 偷看卡，且叠乘系统 `MediaQuery.textScalerOf(context)`。
- **逐词不跳行原则**：当前句所有单词（已读 / 当前词 / 未读）统一锁定 `FontWeight.w600`，仅切换文字色与背景色，避免词宽变动触发重新折行。

---

## 4. 间距、圆角与触控令牌（`HearTraceSpacing` / `HearTraceRadii`）

统一声明在 `lib/app/app_theme.dart`：

- **4dp 间距网格**：`xs = 4`、`sm = 8`、`md = 12`、`lg = 16`、`xl = 20`、`xxl = 24`。
- **4 档圆角 + 进度条微圆角**：`xs = 2`（进度条/指示条）、`sm = 6`（微徽章/词评分标签）、`md = 12`（默认卡片/字幕行/横幅/输入框）、`lg = 16`（盲听偷看卡/主徽章底板）、`pill = 999`（胶囊按钮/芯片）。
- **最小触控目标**：`kMinTouchTarget = 48.0`（通过 `MaterialTapTargetSize.padded` 或外层 `ConstrainedBox(minWidth: 48, minHeight: 48)` 保证，视觉胶囊高度可紧凑至 `32–36dp`）。
- **动效与 Reduced Motion**：`HearTraceDurations.fast = 150ms`、`HearTraceDurations.scroll = 240ms`；当 `MediaQuery.disableAnimationsOf(context)` 为 `true` 时统一降级为 `Duration.zero`。

---

## 5. 组件状态规范（ThemeData 全局配置 + 播放器页落地）

1. **焦点可见（不只靠颜色）**：全局 `focusColor` 显式配置；自定义可点击组件（盲听偷看键、胶囊操作键、字幕行）均绑定 `Focus` / `InkWell` 并在获得焦点时显示 `2dp` `colorScheme.primary` 外框，满足键盘与辅助设备导航。
2. **扁平克制层级**：`CardThemeData(elevation: 0)`、`AppBarTheme(elevation: 0, scrolledUnderElevation: 0)`、`DividerThemeData(thickness: 1, space: 1, color: outlineVariant)`，以阶梯中性底色与 `1dp` 细描边界定层次。
3. **播放器四处核心组件规范**：
   - **当前句高亮**：`activeCueSurface` + `1dp activeCueBorder` + 左侧 `3×22dp primary` 指示条；统一 `w600` 字重 + 实色逐词高亮，零折行抖动。
   - **非激活句**：实色 `inactiveCueEn` / `inactiveCueZh`（实测 ≥7.7:1），右侧星标与收词图标保证 `48×48dp` 触控热区且图标对比度 ≥6.1:1。
   - **胶囊操作栏 & 精听控制栏**：`_CueActionPill` 外层保证 `minHeight: 48`、`minWidth: 48` 触控热区，视觉胶囊 `radiusPill` + `1dp cueActionBorder`；`_IntensiveToggleButton` 与循环横幅关闭键统一移除过小热区裁剪，保持 ≥48dp 可点击范围。
   - **盲听偷看卡**：上方 `Expanded` 可滚动内容视口 + 下方固定操作区（按钮永不纵跳）；「按住偷看当前句」支持按住偷看/松手隐藏及键盘焦点触发（带 `2dp` 焦点框与 `≥48dp` 高度），卡片内中英字幕跟随 `SubtitleFontSize`，在 `360dp + 1.3×` 字体下稳定不溢出。
