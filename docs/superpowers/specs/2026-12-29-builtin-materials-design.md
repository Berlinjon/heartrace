# 听迹 · HearTrace 内置分级素材设计文档（方案 A）

日期：2026-12-29  
状态：待用户确认

## 1. 背景与目标

参考 `Berlinjon/Echo-Loop` 的 `assets/demo/` 设计思路，为「听迹 · HearTrace」新增一套 **A1–C2 共 6 篇 CEFR 分级内置英语听力素材**，让新用户无需自行寻找音频和字幕，打开 App 就能按难度体验完整的精听流程（字幕同步、盲听、单句循环、AB 复读、收藏）。

### 目标
- 提供 **6 篇 100% 原创** 的 CEFR 分级短篇素材（A1、A2、B1、B2、C1、C2 各 1 篇），每篇约 30–45 秒、6–8 句话。
- 每篇自带 **中英双语 `.srt` 字幕**（发挥听迹已有双语同步能力），时间轴与音频精确对齐。
- 在 App 内提供 **「内置素材」选择页**：展示难度标签、标题、场景简介、句数与时长，支持**单篇添加**和**一键全部添加**，并标识已添加状态（避免重复误加）。
- 保留现有入门示例 [`sample_en.mp3`](file:///home/antigravity/Berlinjon/tingjian/assets/sample/sample_en.mp3) 及现有测试用例兼容性。

### 非目标（MVP 不做）
- 不做在线播客订阅或远程 CDN 按需下载。
- 不做词级时间戳（`.words.json`），听迹当前以句为单位同步与循环。
- 不修改现有 SQLite 表结构（不做 schema 迁移）。
- 不做 AI 实时生成/翻译或跟读评测。

### 反目标（严格避免）
- **严禁**复制 `Echo-Loop` 仓库中的任何 `.m4a`、`.srt`、`.words.json` 或代码（`Echo-Loop` 为 PolyForm Noncommercial 1.0.0 协议，而听迹要求 100% 净室原创）。
- 不让内置音频把安装包撑大（新增 6 篇音频总计控制在 **~2–2.5 MB** 以内）。

## 2. 约束条件
- **合规**：所有文稿、中文翻译、音频、UI 和代码均为 100% 净室原创。
- **离线优先**：所有 6 篇素材打包进 `assets/builtin/`，零网络依赖。
- **数据库兼容**：保持 `AppDatabase.schemaVersion == 2` 不变，通过 `audioRelPath` 前缀 `media/builtin_<id>_` 识别某篇内置素材是否已加入资料库。
- **现有环境**：当前 Linux 容器已安装 `flutter`、`dart`、`python3`，未预装 `edge-tts` / `ffmpeg`；实施阶段需安装（或使用可用 TTS 方案）来合成 `.mp3` 与生成精确时间戳 `.srt`。

## 3. 方案对比与选型

| 方案 | 做法 | 优点 | 缺点 | 结论 |
|---|---|---|---|---|
| **方案 A（已选）** | 本地打包 6 篇原创 A1–C2 双语素材 + 「内置素材」选择页 | 完全离线、包体增量小（~2 MB）、误删后可随时单独加回、已有音频时也能浏览添加 | 后续增删素材需随版本发布 | **采用** |
| 方案 B | 本地打包 6 篇原创 A1–C2 素材 + 沿用单按钮一键全部写入 | 改动最小 | 无法按难度单篇添加，删除后不好找回，空库一键塞入 6–7 条偏拥挤 | 未采用 |
| 方案 C | 远程清单 + CDN 按需下载 | 易扩充海量素材、不占包体 | 需托管与网络、离线首次不可用、超出 MVP 范围 | 未采用 |

## 4. 详细设计

### 4.1 6 篇原创 A1–C2 素材规划

主题与 `Echo-Loop` 的难度梯队对标，但文稿、场景、人物和句式全部重新原创：

| ID | 级别 | 标题 | 场景简介 | 预计句数 / 时长 |
|---|---|---|---|---|
| `a1_coffee_shop` | A1 | 咖啡店点单 | 简单日常礼貌点单、价格与取餐时间 | 7 句 / ~30–35s |
| `a2_weekend_trip` | A2 | 更改周末行程 | 与朋友协商改期出发时间与集合地点 | 7 句 / ~35–40s |
| `b1_remote_work` | B1 | 居家办公与专注 | 讨论远程工作如何划分工作和休息边界 | 7 句 / ~35–45s |
| `b2_team_feedback` | B2 | 有效的团队反馈 | 阐述建设性反馈对团队信任与成长的作用 | 7 句 / ~35–45s |
| `c1_city_library` | C1 | 社区空间的改造 | 较书面地讨论公共图书馆转型为多功能社区中心 | 7 句 / ~40–45s |
| `c2_digital_attention` | C2 | 数字时代的注意力 | 高级议论文体，探讨信息过载下的专注与判断力 | 7 句 / ~40–45s |

### 4.2 资源目录与命名

```text
assets/
  sample/                    # 保留原有入门示例
    sample_en.mp3
    sample_bilingual.srt
  builtin/                   # 新增 6 篇 A1–C2 原创素材
    a1_coffee_shop.mp3
    a1_coffee_shop.srt
    a2_weekend_trip.mp3
    a2_weekend_trip.srt
    b1_remote_work.mp3
    b1_remote_work.srt
    b2_team_feedback.mp3
    b2_team_feedback.srt
    c1_city_library.mp3
    c1_city_library.srt
    c2_digital_attention.mp3
    c2_digital_attention.srt
```

在 [`pubspec.yaml`](file:///home/antigravity/Berlinjon/tingjian/pubspec.yaml) 的 `flutter.assets` 中声明 `assets/builtin/` 目录。

音频规格建议：单声道、64 kbps MP3（人声清晰且体积小，40 秒约 320 KB，6 篇总计约 2 MB）。

### 4.3 数据结构与服务层

新增 `lib/features/library/builtin_materials.dart`：
- `BuiltinMaterial` 不可变模型：`id`、`level`（`A1`–`C2`）、`title`、`summary`、`audioAsset`、`subtitleAsset`、`durationSec`、`cueCount`。
- `kBuiltinMaterials` 常量列表：按 A1 → C2 顺序定义 6 篇素材元数据。
- `BuiltinMaterialsService`：
  - `isInstalled(BuiltinMaterial item, List<MediaItem> existing)`：通过 `audioRelPath` 是否包含 `builtin_${item.id}_` 判断该篇是否已在资料库中。
  - `install(BuiltinMaterial item)`：将 `audioAsset` 复制到 `<docsDir>/media/builtin_${item.id}_<timestamp>/audio.mp3`，解析 `subtitleAsset` 为双语 `BilingualCue` 列表，调用 `db.insertMediaWithLines(...)` 写入数据库。失败时自动清理临时目录。
  - `installAll(List<MediaItem> existing)`：依次添加尚未添加的素材，返回新添加数量。

在 [`library_providers.dart`](file:///home/antigravity/Berlinjon/tingjian/lib/features/library/library_providers.dart) 中注册 `builtinMaterialsServiceProvider`。

保留原有 [`sample_data.dart`](file:///home/antigravity/Berlinjon/tingjian/lib/features/library/sample_data.dart) 和 `sampleDataServiceProvider`，避免破坏现有测试和入门按钮逻辑。

### 4.4 界面与交互

1. **新增 `lib/features/library/builtin_materials_page.dart`**：
   - AppBar 标题：`内置素材`，右侧提供「全部添加」按钮（若 6 篇均已添加则禁用/显示「已全部添加」）。
   - 列表展示 6 张卡片（按 A1–C2 排序）：
     - 左侧醒目的难度徽章（`A1`–`C2`，按初/中/高阶使用主题色系区分）。
     - 中间：标题、一句话场景简介、元数据（如 `7 句双语 · 约 35 秒`）。
     - 右侧：未添加时显示「添加」按钮；已添加时显示「已添加」状态（可点击直接打开播放，或保持禁用提示）。
   - 顶部/底部 SnackBar 反馈添加结果（如「已添加到资料库」或「已添加 N 篇内置素材」）。

2. **更新 [`library_page.dart`](file:///home/antigravity/Berlinjon/tingjian/lib/features/library/library_page.dart)**：
   - AppBar 右侧新增入口按钮（如图标 + 文案或 `IconButton` tooltip `内置素材`），方便用户无论资料库是否为空都能随时打开。
   - 空状态 `_EmptyLibraryView` 中保留原有 `load_sample_material_btn`（「加载示例资料」），并新增「浏览内置素材 (A1–C2)」按钮跳转到 `BuiltinMaterialsPage`。

### 4.5 测试与验证计划
- 单元测试（`test/builtin_materials_test.dart`）：
  - 验证 6 篇素材元数据完整、资产文件存在且 `.srt` 可正常解析为双语字幕（每句含英文和中文，时间戳递增且无空文本）。
  - 验证 `BuiltinMaterialsService.install` 写入数据库和文件系统、`installAll` 跳过已添加项、失败时清理目录。
- Widget 测试：
  - 验证 `LibraryPage` 可打开 `BuiltinMaterialsPage`。
  - 验证 `BuiltinMaterialsPage` 展示 A1–C2 共 6 项，单篇添加后按钮变为已添加状态。
- 回归验证：`flutter analyze` 与 `flutter test` 全量通过。

## 5. 留给实现阶段的细节
- 具体语音合成工具选择（优先尝试 `edge-tts` + `ffmpeg` 生成自然英文人声并提取精确句级时间戳；若容器网络/安装受限，再与用户确认替代方案）。
- 各难度级别徽章的具体配色细节，沿用当前 Material 3 `ColorScheme`。
