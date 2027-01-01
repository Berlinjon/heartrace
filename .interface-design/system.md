# 听迹（HearTrace）UI 设计系统规范

> **定位**：本项目唯一跨会话 UI 设计标准（遵循 `interface-design` 规范持久化机制）。
> **使用规则**：后续任何涉及主题、颜色、字阶、间距、圆角、组件样式或交互可达性的改动，必须先查阅本文件；若设计决定发生变更，须先更新本文件并写入「变更记录」，再修改 Dart 代码。
> **技术栈边界**：Flutter + Material 3（`material_ui`），所有动效与组件均使用 Flutter 原生实现，不引入任何 React / Web 组件库或外部移植代码。

---

## 1. 设计原则

听迹是一款纯本地离线优先的英语精听与泛听工具，核心场景是**长时间专注收听、反复单句精听、盲听检验与跟读复练**。所有界面决策服从以下四条原则：

1. **安静（Calm）**：界面退居声音与字幕之后。拒绝高饱和装饰、炫技渐变、冗余阴影与视觉噪音，让视觉能耗尽可能低，支持 30–60 分钟连续精听不疲劳。
2. **专注（Focused）**：每一屏只突出一个主任务。播放页以字幕阅读与核心精听操作为主角；列表页以快速进入下一次练习为主角。
3. **精听优先（Intensive-Listening First）**：
   - 字幕清晰、稳定、不跳行（逐词高亮不改变字宽导致折行抖动）。
   - 单句循环、AB 复读、盲听偷看、跟读/收词等高频动作在单手握持和小屏大字号下始终可达（触控热区 ≥48dp）。
   - 时间与进度一律使用等宽数字（`tabularFigures`），播放跳秒不抖动。
4. **诚实克制（Honest & Grounded）**：严格展示真实本地数据。无音频、无字幕、无收藏或无统计时展示明确空状态与可执行入口，绝不用假数据或装饰性占位填充。

---

## 2. 现状盘点快照（v1.3.0 基线）

以下为对 `lib/app/`、`lib/core/` 与 `lib/features/` 六个模块的实际代码提取结果：

### 2.1 全局与核心层（`lib/app/`、`lib/core/`）
- **主题定义**（`lib/app/app.dart`）：仅配置 `ThemeData(colorSchemeSeed: Color(0xFF2E7D6B), useMaterial3: true)`（浅/深双套）；未配置 `textTheme`、`cardTheme`、`chipTheme`、`inputDecorationTheme`、`filledButtonTheme`、`segmentedButtonTheme`、`sliderTheme` 或语义色 `ThemeExtension`。
- **导航外壳**（`lib/app/app_shell.dart`）：底部 3 标签 `NavigationBar`（资料库 / 收藏 / 设置），上方直接叠放 `MiniPlayerBar`。
- **核心 UI 配置**（`lib/core/`）：
  - `app_settings.dart`：字幕字号 3 档缩放因子 `small = 0.875`、`medium = 1.0`、`large = 1.1875`；主题模式 `system / light / dark`。
  - `subtitle_sync.dart`：字幕模式 `bilingual / englishOnly / chineseOnly / hidden`、逐词游标定位与关键词挖空。
  - `audio_models.dart`：倍速档位与 `MM:SS` 时长格式化。
  - `study_stats.dart` / `review_schedule_service.dart`：学习时长中文格式化与 `1→3→7→14天` 复习周期文案。

### 2.2 六大功能模块现状
| 模块 | UI 载体文件 | 现有视觉与布局特征 |
|---|---|---|
| **player** | `player_page.dart`、`subtitle_sync_view.dart`、`mini_player_bar.dart`、`shadowing_practice_sheet.dart` | 字幕行使用 `primaryContainer @ 0.65` 与 `3dp` 左侧竖条；逐词高亮混用 `w700/w600/w500`；胶囊操作栏高度 ~26dp；精听栏按钮 `minHeight: 34`；盲听页用裸 `GestureDetector`；跟读评分与听写核对含硬编码 `Colors.orange.shade800` / `Colors.green.shade800` / `Colors.green`；弹窗水平内边距混用 `20` 与 `24` |
| **library** | `library_page.dart`、`import_page.dart`、`builtin_materials_page.dart` | 页面水平内边距 `16`；卡片圆角 `14`，带 `outlineVariant @ 0.5` 1dp 描边；搜索框带 `OutlineInputBorder` + 自定义 `contentPadding(12, 8)`；筛选条固定 `height: 44`；`ImportPage` 输入框为无框下划线风格 |
| **favorites** | `favorites_page.dart` | 顶部 `SegmentedButton` + `OutlineInputBorder` 搜索框（未统一 `contentPadding` 与图标尺寸）；列表行无圆角卡片，使用 `Divider(height: 1)` 分隔；原地试听高亮为 `primaryContainer @ 0.35`；已删除音频标签圆角 `6` |
| **review** | `review_providers.dart`（UI 承载于 `library_page.dart` 的 `_DueReviewCard`） | 使用 `primaryContainer @ 0.45` + `primary @ 0.25` 描边，圆角 `14`；「已复习」按钮设 `visualDensity: compact` + `tapTargetSize: shrinkWrap`（热区 <48dp） |
| **stats** | `study_stats_providers.dart`（UI 承载于 `library_page.dart` 的 `_StudyStatsCard`） | 三列指标卡使用 `surfaceContainerLow` + `outlineVariant @ 0.5` 描边，圆角 `14`，中间竖向 `1×24dp` 分割线，数值已启用 `tabularFigures` |
| **settings** | `settings_page.dart`、`pronunciation_settings_page.dart`、`privacy_policy_page.dart`、`licenses_page.dart` | 分节标题 `labelLarge + primary + w600`；页内边距 `16`（`PrivacyPolicyPage` 为 `20`）；信息提示块圆角 `12`、状态条圆角 `10`、许可证徽章圆角 `6`；更新弹窗确认键用 `FilledButton`，清除配置弹窗用 `TextButton` |

---

## 3. 色板规范（浅色 & 深色模式）

> **核心规则**：所有页面严禁硬编码 `Color(...)`、`Colors.green`、`Colors.orange` 等字面量；所有色彩必须从唯一主题定义（`Theme.of(context).colorScheme` 与项目自定义 `ThemeExtension`）读取。**禁止**在文字上叠加低透明度（如 `@ 0.58`）或对半透明文字再叠半透明容器（双层衰减会击穿 WCAG AA 对比度）。

### 3.1 品牌种子与主色策略
| 令牌 | 值 / 来源 | 设计理由（为什么是这个值） |
|---|---|---|
| `brandSeed` | `#2E7D6B`（沉静青黛绿） | 保留听迹既有品牌识别；色相 ~166°、中低明度（L≈34%）与克制饱和度（S≈46%），在长时间阅读双语字幕时比高饱和蓝/绿更不易引起视觉残影，兼具浅/深双模式的 M3 HCT 衍生稳定性 |
| `primary` / `onPrimary` | 由 `ColorScheme` 统一生成并在 `DESIGN.md` 固化 | 仅用于主播放按钮、当前句左侧指示条、当前朗读词强调与关键状态，单屏主色占比 ≤10%，维持安静基调 |
| `surface` / `surfaceContainer*` | Material 3 表面层级（`surface` → `surfaceContainerLow` → `surfaceContainer` → `surfaceContainerHigh`） | 用微弱亮度阶梯替代投影来区分层级（卡片、迷你播放条、弹窗内嵌块），深色模式下比阴影更清晰 |

### 3.2 自定义语义扩展色（替代现存硬编码色）
用于跟读发音评分（准确 / 可更清晰 / 错误）、听写拼写核对、复读状态等场景，必须按浅/深两套分别标定，确保正文对比度 ≥4.5:1、容器内文字 ≥4.5:1：

| 语义角色 | 浅色前景 / 容器背景 | 深色前景 / 容器背景 | 设计理由 |
|---|---|---|---|
| **Success**（准确/通过） | `#1B6B46` / `#E3F4EB` | `#7AD9A8` / `#143828` | 原代码 `Colors.green.shade800` 在深色背景下对比度不足 3:1；双套独立标定可保证浅色 >6.0:1、深色 >7.0:1，且与 `#2E7D6B` 品牌色相协调 |
| **Warning**（可更清晰/提示） | `#9A5200` / `#FFF0DB` | `#FFB866` / `#3D260A` | 原代码 `Colors.orange.shade800` 在深色模式下发暗难辨；收敛为暖琥珀双套，浅/深模式下对比度均 ≥5.5:1 |
| **Error**（读错/失败） | `colorScheme.error` / `colorScheme.errorContainer` | `colorScheme.error` / `colorScheme.errorContainer` | 直接复用 M3 标定错误色组，保证全站错误反馈一致 |

### 3.3 字幕与容器透明度收敛（禁止随意写 `alpha`）
将当前 18+ 处临时 `withValues(alpha: ...)` 收敛为 4 个语义透明度等级，且**仅用于非文本容器/描边**，文本对比度一律通过实色角色保证：

| 令牌 | 数值 | 适用场景 | 理由 |
|---|---|---|---|
| `borderSubtle` | `outlineVariant` @ `0.55` | 卡片描边、分组竖线 | 1dp 轻描边界定边界而不抢视线，消除 `0.5 / 0.6` 漂移 |
| `surfaceTintSubtle` | `primaryContainer` @ `0.40` | 轻强调卡片（复习卡、隐私说明、收藏试听高亮） | 替代 `0.35 / 0.45`，作为轻量语境底色 |
| `surfaceTintActive` | `primaryContainer` @ `0.75`（或主题显式实色 `activeCueSurface`） | 当前播放字幕行、盲听偷看卡 | 提高底色稳定度，配合实色 `onPrimaryContainer` 确保文本对比度稳定 ≥4.5:1 |
| `wordHighlightBg` | `primary` @ `0.16` | 当前朗读词背景、挖空词底色 | 替代 `0.14 / 0.18`，既能瞬时锁定当前词又不遮蔽字形 |

---

## 4. 字阶与排版规范

### 4.1 字阶映射（基于 Material 3 语义槽位）
全站禁止裸写 `TextStyle(fontSize: ...)`，统一使用 `Theme.of(context).textTheme`：

| 角色 | M3 槽位 | 默认字号 / 字重 | 行高 | 适用场景 | 理由 |
|---|---|---|---|---|---|
| 数值大指标 | `headlineSmall` | `24sp` / `w700` | `1.2` | 发音总分等单点核心数值 | 与次级指标（16sp）形成 1.5× 清晰层级 |
| 页面/空态主标题 | `titleLarge` | `22sp` / `w600` | `1.3` | 盲听主标题、无字幕主标题 | 安静克制，不用更大 `display` 抢夺空间 |
| 弹窗/分节主标题 | `titleMedium` | `16sp` / `w600` | `1.35` | BottomSheet 标题、生词词头、隐私条款小节 | 移动屏一屏可见性最佳的标题字号 |
| 卡片标题/表单项标题 | `titleSmall` | `14sp` / `w600` | `1.35` | 设置小项、素材标题、统计数值、卡片抬头 | 与正文同宽但以 `w600` 区分层级 |
| 正文/英文字幕基准 | `bodyLarge` | `16sp` / `w400` | `1.45` | 英文字幕基准、难句主文本 | 16sp 为移动端长时阅读最舒适基准字号；1.45 行高避免英文字母上下行（g/y 与 h/l）粘连 |
| 次正文/中文字幕基准 | `bodyMedium` | `14sp` / `w400` | `1.40` | 中文字幕基准、常规正文、迷你播放条标题 | 英文 16sp / 中文 14sp 的 1.14× 比例让双语并排时视觉重心保持在英文原句 |
| 辅助说明 | `bodySmall` | `12sp` / `w400` | `1.45` | 副标题、说明文案、时间戳、词典例句 | 最小可读说明字号，配合 ≥4.5:1 颜色确保可读 |
| 页面级分节眉标 | `labelLarge` | `14sp` / `w600` | `1.3` | 设置页/工具面板分组标题、按钮文字 | 与正文区分，配合 `primary` 色做轻引导 |
| 状态条/紧凑数字 | `labelMedium` | `12sp` / `w500` | `1.3` | 循环横幅、跟读进度计数 | 紧凑条内保持高可读性 |
| 微徽章/胶囊文字 | `labelSmall` | `11sp` / `w500` | `1.25` | 胶囊按钮文案、词源标签、许可证徽章 | 仅用于短词（2–4 字），不用于长句 |

### 4.2 字幕三档缩放（唯一来源：`SubtitleFontSize`）
- 缩放系数保持 `small = 0.875`（英 `14sp` / 中 `12.25sp`）、`medium = 1.0`（英 `16sp` / 中 `14sp`）、`large = 1.1875`（英 `19sp` / 中 `16.6sp`）。
- **理由**：相邻档位呈 ~1.14×–1.19× 温和等比，大号接近 19sp 满足护眼需求且在 360dp 屏宽下每行仍能容纳 5–7 个英文词，不致频繁断词。
- **覆盖范围约定**：字幕缩放不仅应用于 `SubtitleSyncView`，第二步起同步覆盖 **盲听偷看卡**（后续覆盖跟读面板原文），保证用户调节字幕字号后在所有字幕阅读场景一致生效。
- **系统字体放大兼容**：始终叠乘系统 `MediaQuery.textScalerOf(context)`，禁止用 `TextScaler.noScaling` 强锁死（确保系统 1.3× 字体放大时可用且布局不破）。

### 4.3 行高与等宽数字
- **行高收敛为 3 档**（消除现有 6 档零散值）：
  - `1.30`：标题、单行标签与数字指标
  - `1.40`：中文字幕与卡片摘要
  - `1.45`：英文字幕、长段落与说明正文（长段隐私条款上限 `1.50`）
- **等宽数字（`FontFeature.tabularFigures()`）**：所有动态变化或对齐展示的数字必须启用，包括：播放进度、总时长、倍速、循环起止时间、睡眠倒计时、字幕偏移量、跟读计数、学习统计、列表播放进度与收藏时间戳。

---

## 5. 间距、圆角、密度与动效规范

### 5.1 间距网格（4dp 基准）
全面采用 **4dp 基准网格**，禁止新增 `5 / 6 / 10 / 13 / 14 / 18` 等非 4dp 偏移值（存量非播放器页按排期收敛）：

| 令牌 | 数值 | 适用场景 | 理由 |
|---|---|---|---|
| `spaceXs` | `4dp` | 图标与短标签间距、双语中英文行距、元素紧耦合间距 | 最小可读视觉缝隙，让中英两行归属同一句而非割裂 |
| `spaceSm` | `8dp` | 同组控件间距（Chip/按钮 Wrap `spacing`）、段落小间距、卡片内次级间距 | 移动端最稳健的组件间隙，兼顾紧凑与防误触 |
| `spaceMd` | `12dp` | 卡片内边距（紧凑卡片）、列表项内纵向间距、组件与内容块间距 | 适合高频信息密度（字幕行、收藏项、弹窗内卡片） |
| `spaceLg` | `16dp` | **页面标准水平内边距**、主分区纵向间距、常规卡片内边距 | Android / iOS 双端最通用安全边距，在 360dp 宽屏保留 328dp 有效内容宽度（>91%） |
| `spaceXl` | `20dp` | **BottomSheet 统一水平与底部内边距**、大型内容区间距 | 弹窗圆角与视觉重心需要略宽于普通页面的呼吸感 |
| `space2xl` | `24dp` | 空状态/盲听状态最大水平留白、表单大区块分隔 | 居中引导场景避免长行贴边 |

### 5.2 圆角体系（4 档 + 进度条微圆角）
将当前 9 种圆角（`2 / 3 / 6 / 8 / 10 / 12 / 14 / 18 / 24`）收敛为清晰 4 档：

| 令牌 | 数值 | 适用场景 | 理由 |
|---|---|---|---|
| `radiusXs` | `2dp` | 进度条、时间轴标记、激活句左侧 3dp 指示条 | 细长条（2–6dp 高）使用 2dp 形成柔和端头 |
| `radiusSm` | `6dp` | 词源/许可证徽章、已删除标签、发音词高亮块、行内小提示 | 小型内联容器（高度 20–24dp），圆角过大易截断文字 |
| `radiusMd` | `12dp` | **默认卡片圆角**：字幕激活行、信息卡片、错误横幅、弹窗内嵌句卡、复习/统计卡 | M3 中等容器标准圆角，在紧凑精听界面中克制而温和 |
| `radiusLg` | `16dp` | 强调型大容器：盲听偷看卡、空状态/盲听主徽章底板 | 与 12dp 常规卡片拉开层级，表达焦点卡片状态 |
| `radiusPill` | `999dp`（全圆角） | 胶囊操作按钮、盲听「按住偷看」主按钮、Chip | 明确传达「可点按操作」的触控语义，与 12dp 信息容器区分 |

### 5.3 触控密度与最小热区
- **触控下限**：所有可点击控件（按钮、图标键、胶囊操作键、筛选 Chip、单句操作键、盲听按钮）**有效点击热区 ≥ 48×48dp**（符合 WCAG 2.5.5 / Material 3 无障碍下限）。
- **视觉紧凑与热区分离**：精听界面需要高信息密度，允许视觉外框保持紧凑（如胶囊视觉高 `32–36dp`），但外层点击热区必须通过 `MaterialTapTargetSize.padded` 或 `ConstrainedBox(minWidth: 48, minHeight: 48)` 补足，禁止在高频操作上使用 `BoxConstraints.tightFor(width: 28, height: 28)` 或 `tapTargetSize: MaterialTapTargetSize.shrinkWrap` 裁剪热区。

### 5.4 动效与 Reduced Motion
- **标准时长**：
  - 状态反馈微动效（指示条高度、按钮状态色切换）：`150ms`，`Curves.easeOut`
  - 字幕自动跟随滚动：`240ms`（视口内）/ `180ms`（跳转微调），`Curves.easeOutCubic`
- **Reduced Motion 降级规则**：所有显式与隐式动效必须检测 `MediaQuery.disableAnimationsOf(context)`。当为 `true` 时：
  - `AnimatedContainer` / `AnimatedSwitcher` 时长降为 `Duration.zero`；
  - 字幕跟随滚动改用直接定位（`duration: Duration.zero` 或 `jumpTo`），避免引发前庭不适。

---

## 6. 核心组件规范

1. **当前字幕行（Active Cue Tile）**：
   - 底色 `activeCueSurface`（实色或稳定高亮容器），圆角 `radiusMd (12dp)`，左侧 `3×22dp` `primary` 竖条。
   - **逐词高亮防跳动**：整句锁定统一字重（不随朗读词切换 `w500/w600/w700`），当前词用 `primary` 前景 + `wordHighlightBg` 背景标记，已读词与未读词使用满足 ≥4.5:1 的实色阶区分。
   - **非激活句**：英文使用 `onSurface` 高可读色，中文使用实色 `onSurfaceVariant`（禁止再叠 `<1.0` alpha），保证浅/深色下实测对比度 ≥4.5:1。
2. **当前句胶囊操作栏（Cue Action Bar）**：
   - 位于当前句下方，使用 `Wrap` 自动换行以兼容 360dp + 1.3× 字体。
   - 胶囊圆角 `radiusPill`，视觉紧凑（内边距 `horizontal: 12, vertical: 6`），**点击热区 ≥48dp 高度**，支持焦点框（不只是颜色变化）。
3. **盲听偷看卡与操作区（Blind Listening View）**：
   - 上方内容区与下方操作区层级固定分离：偷看态与隐藏态切换时，下方「按住偷看当前句」与「显示字幕」按钮位置保持稳定不跳动；内容区支持内部滚动，防止长句 + 1.3× 字号把按钮挤出视口。
   - 「按住偷看」必须采用可聚焦、带 `Semantics(button: true)` 与可见焦点边框的交互控件（支持按住偷看，并在键盘/辅助功能激活时可切换查看），禁止裸 `GestureDetector`。
   - 偷看卡内中英字幕跟随 `SubtitleFontSize` 与系统字号缩放，对比度 ≥4.5:1。
4. **信息卡片（Stats / Review / Builtin / Info）**：
   - 零阴影（`elevation: 0`），`surfaceContainerLow` 底色 + `1dp borderSubtle` 描边 + `radiusMd (12dp)` 圆角，内边距 `12dp`（紧凑）或 `16dp`（标准）。
5. **BottomSheet（倍速 / 精听工具 / 收词 / 听写 / 跟读）**：
   - 统一开启 `showDragHandle: true`，内容区统一 `SafeArea` + `EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset)`，标题 `titleMedium`。
6. **输入框（Search / Form）**：
   - 统一使用 `OutlineInputBorder(borderRadius: BorderRadius.circular(12))` 与 `isDense: true`，由 `ThemeData.inputDecorationTheme` 集中定义。
7. **分节标题（Section Header）**：
   - 页面级分节：`labelLarge` + `primary` + `w600`，`EdgeInsets.fromLTRB(16, 16, 16, 8)`。
   - 弹窗/卡片内小节：`titleSmall` + `onSurfaceVariant` + `w600`。
8. **空状态与错误态**：
   - 居中 `Column`，最大水平留白 `24dp`；图标 `48dp`（常规空态 `onSurfaceVariant`，错误态 `error`），标题 `titleSmall`，说明 `bodySmall (onSurfaceVariant)`，主操作用 `FilledButton.tonalIcon`。

---

## 7. 六模块不一致清单与统一排期

### 7.1 第二步随播放器页优先消除（7 项 — 已于 v0.2 / PR #2 消除）

| # | 状态 | 模块 / 文件 | 现状问题 | 统一落地与理由 |
|---|---|---|---|---|
| **P1** | 已消除 | `player` (`subtitle_sync_view.dart`) | 逐词高亮在 `w700`（当前词）/ `w600`（已读）/ `w500`（未读）之间切换字重，且未读词使用 `onPrimaryContainer @ 0.58` | 激活句全句锁定 `w600` 字重，仅通过 `HearTraceColors` 实色（`activeWordText / activeWordBackground`、`activeCueUpcomingText`）区分状态；消除字宽跳动，未读词对比度提升至 6.87:1（浅）/ 7.15:1（深） |
| **P2** | 已消除 | `player` (`subtitle_sync_view.dart`、`player_page.dart`) | 非激活中文 `onSurfaceVariant @ 0.82`、盲听提示 `onPrimaryContainer @ 0.70` 叠半透明底色，对比度跌破 4.5:1 | 全面切换 `HearTraceColors` 实色角色（无透明度衰减）；非激活英文 ≥12.8:1、中文 7.70:1、图标 ≥6.14:1，盲听偷看卡全文字 ≥6.97:1 |
| **P3** | 已消除 | `player` (`subtitle_sync_view.dart`、`player_page.dart`) | `_CueActionPill` 高 ~26dp、非激活行按钮 `28×28dp`、精听按钮 `minHeight: 34`、循环横幅关闭键 `32×32dp` | 胶囊视觉保持紧凑，外层触控热区全部补足 ≥48×48dp（`MaterialTapTargetSize.padded` / 48dp 最小约束），焦点态显示 `2dp` 边框 |
| **P4** | 已消除 | `player` (`player_page.dart`) | 盲听偷看卡为裸 `GestureDetector`（无焦点/无障碍语义），切换偷看时高度突变把下方按钮顶飞，且忽略 `subtitleFontSize` | 拆分为「上方弹性可滚动视口 + 下方固定操作区」两段式层级，偷看按钮升级为可聚焦语义按钮并带可见焦点环，偷看文字跟随 `subtitleFontSize` |
| **P5** | 已消除 | `player` (`shadowing_practice_sheet.dart`、`player_page.dart`) | 硬编码 `Colors.orange.shade800`、`Colors.green.shade800`、`Colors.green` | 迁移至 `HearTraceColors` 语义色（`successForeground/Container`、`warningForeground/Container`），浅/深模式对比度均 ≥5.23:1 |
| **P6** | 已消除 | `player` (`player_page.dart`) | `_TransportControls` 右侧固定 `SizedBox(width: 64)`，字幕模式条 + 两个图标按钮单行无弹性保护 | 改为弹性/自适应布局，通过 360dp + 1.3× 字体放大无溢出测试 |
| **P7** | 已消除 | `player` (`subtitle_sync_view.dart`、`player_page.dart`) | 动效未响应 `MediaQuery.disableAnimationsOf(context)` | 接入 `disableAnimationsOf`，减弱动效开启时动画时长降为 `Duration.zero` 并直接定位 |

### 7.2 后续排期跟进（7 项，本轮仅记录不改非播放器页）

| # | 模块 / 文件 | 现状问题 | 统一建议 | 理由 |
|---|---|---|---|---|
| **F1** | `library` / `review` / `stats` / `settings` / `favorites` | 圆角混用 9 档（`2/3/6/8/10/12/14/18/24`），例如资料库卡片 `14dp`、设置提示块 `12dp`、状态条 `10dp` | 统一收敛到 4 档规范：`sm(6) / md(12) / lg(16) / pill(999)` + 进度条 `2dp` | 减少视觉碎片感，让所有模块共享一套形状语言 |
| **F2** | `library` / `favorites` / `settings` / `player` | 页面内边距混用 `16/20/24/28`，弹窗混用 `20/24`，间距含 `5/6/10/13/14/18` | 统一到 4dp 网格（页 `16dp`、弹窗 `20dp`、空态 `24dp`） | 建立可预测的视觉节奏并简化后续开发心智 |
| **F3** | `library` (`import_page.dart:154`、`library_page.dart:237`)、`favorites` (`favorites_page.dart:256`) | `ImportPage` 为无框下划线输入框；资料库与收藏搜索框图标尺寸（20 vs 24）和 `contentPadding` 不一致 | 统一走 `ThemeData.inputDecorationTheme`（`OutlineInputBorder` + 12dp 圆角） | 让全站表单与搜索体验一致 |
| **F4** | `settings` / `library` / `review` / `player` | 分节标题存在 4 种写法（`labelLarge+primary`、`titleMedium`、`labelLarge+onSurfaceVariant`、`titleSmall+primary+w700`） | 页面级统一 `labelLarge + primary + w600`，卡片/弹窗内统一 `titleSmall + onSurfaceVariant + w600` | 稳定信息层级，用户扫一眼即可识别区块边界 |
| **F5** | `player` vs 其余页面、`library` vs `settings` 弹窗 | 仅 `PlayerPage` 设置 `centerTitle: true`；删除/清除确认弹窗用 `TextButton`，更新弹窗用 `FilledButton` | 统一 AppBar 标题对齐策略；弹窗主确认用 `FilledButton`（危险操作用 `error` 色），取消用 `TextButton` | 避免跨页导航栏跳动与弹窗主次按钮混淆 |
| **F6** | `player` (`mini_player_bar.dart`)、`library` (`library_page.dart:305`)、`favorites` (`favorites_page.dart:496`) | 播放时间/进度文本缺少 `FontFeature.tabularFigures()` | 补齐所有时间与进度数字的等宽数字特性 | 防止迷你播放条每秒刷新时文本左右抖动 |
| **F7** | `library` (`library_page.dart:261,507`)、`review` (`_DueReviewCard`) | 筛选条固定 `SizedBox(height: 44)` 在 1.3× 字体下易裁剪；「已复习」按钮 `compact + shrinkWrap` 热区不足 48dp | 筛选条改为自适应最小高度（`ConstrainedBox(minHeight: 48)`），「已复习」放开触控热区 | 保障小屏大字体下全站不破版、易点按 |

---

## 8. 验收清单（含 Hallmark Floor 必检项）

以后每一个涉及 UI 的 PR 提交前必须逐项自检并在 PR 描述中附实测依据：

- [ ] **对比度（WCAG AA / Hallmark Floor）**：
  - 常规正文、双语字幕（激活句已读/未读/当前词、非激活句中英文）、盲听遮罩与偷看卡文字对比度 **≥ 4.5:1**（浅色 + 深色均测）。
  - 大字（≥18pt / ≥14pt 粗体）与功能图标/边框对比度 **≥ 3.0:1**（浅色 + 深色均测）。
  - 禁止在文本上叠低透明度或双层半透明叠加。
- [ ] **焦点可见（不只靠颜色）**：
  - 所有交互控件在键盘/外设/辅助焦点下均有清晰可见的焦点指示（边框、轮廓或高对比高亮环），不单纯依赖文字或背景色微调来表达焦点/选中态。
- [ ] **Reduced Motion 动效降级**：
  - 开启系统「减弱动态效果」（`MediaQuery.disableAnimationsOf(context) == true`）时，字幕跟随滚动、激活条动画、偷看状态切换等动效自动降级为无动画/瞬时切换，无眩晕位移。
- [ ] **小屏大字体布局稳固（360dp 宽 + 1.3× 字体放大）**：
  - 在逻辑宽度 `360dp`、文本缩放 `1.3×` 条件下，页面无 `RenderFlex overflow`、文字不被裁切遮挡；
  - 所有高频按钮触控热区 **≥ 48×48dp**；
  - 盲听模式下「按住偷看当前句」与「显示字幕」按钮在偷看前后均稳固可见且可触达。
- [ ] **不编造事实（诚实空状态）**：
  - 无音频、无字幕、无收藏、无复习、无统计数据时展示真实空状态与清晰引导，绝不使用假数据或虚构指标填充界面。
- [ ] **规范收敛与零越界**：
  - 新增/修改页面无散落硬编码色值与字号，统一读取唯一主题定义；
  - 纯 UI PR 不改动功能逻辑与数据层，现有单元测试与 Widget 测试全绿，CI（`flutter analyze` + `flutter test`）全绿。
  - 若设计决定有变动，已同步更新 `.interface-design/system.md` 与下方变更记录。

---

## 9. 变更记录

| 日期 | 版本 | 变更内容 | 关联 PR |
|---|---|---|---|
| 2026-12-31 | v0.1 | 初始化听迹 UI 设计系统规范：完成六模块与 `lib/core/` 全量盘点，确立色板/字阶/间距/圆角/组件规范、不一致清单与 Hallmark Floor 验收清单 | PR #13 |
| 2026-12-31 | v0.2 | 新增仓库根目录 `DESIGN.md`（选定 Linear 为主参考，不混搭、不借品牌识别）；收敛主题至唯一定义 `lib/app/app_theme.dart`（浅/深双套 `ColorScheme` + `HearTraceColors` 扩展色）；播放器页四处先行统一并消除 P1–P7 | PR #2（待填） |
