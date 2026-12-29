# 听迹 · HearTrace 设计方案

仓库：[https://github.com/Berlinjon/heartrace](https://github.com/Berlinjon/heartrace)  
官网：[https://heartrace.app](https://heartrace.app)  
包名：Android `applicationId` / `namespace` 与 iOS `PRODUCT_BUNDLE_IDENTIFIER` 均为 `com.berlinjon.heartrace`。Flutter 工程名为 `heartrace`。

## 1. 目标与原则
- 一款专注「英语精听与泛听」的音频学习 App，Flutter + Dart，优先 iOS / Android。
- **净室（Clean-room）原创**：所有代码、UI、文案、资源从零编写，不复制任何第三方开源项目代码。第三方库仅作为依赖引用，且只选 MIT / BSD / Apache-2.0 等可商用许可证，并登记在 `docs/licenses.md`。
- MVP 非目标：AI 翻译、语音识别转字幕、在线播客订阅（仅预留接口）。

## 2. 目录结构
```
lib/
  main.dart
  app/            外壳：路由、主题、底部导航
  core/
    audio/        音频引擎封装
    subtitle/     自研字幕解析（SRT / VTT / LRC）
    database/     本地数据库
    media_source/ 音频来源接口（先本地，预留播客）
  features/
    library/ player/ favorites/ settings/
  l10n/           界面文案（先中文）
docs/  test/  .github/workflows/
```

## 3. 依赖选型
| 用途 | 包 | 引入阶段 |
|---|---|---|
| 状态管理 | flutter_riverpod | M0 |
| 路由 | go_router | M0 |
| 数据库 | drift (SQLite) | M1 |
| 文件导入 | file_picker + path_provider | M1 |
| 简单设置 | shared_preferences | M2 |
| 音频引擎 | just_audio | M2 |
| 后台/锁屏 | audio_service | M2 |

依赖按里程碑逐步引入，避免过早堆砌。

## 4. 字幕策略（MVP）
用户离线导入：单文件双语字幕，或英文/中文各一个文件（按时间轴合并）。

## 5. 里程碑
| 阶段 | 内容 | 可见效果 |
|---|---|---|
| M0 | 工程初始化、骨架、CI | App 打开，底部「资料库/收藏/设置」三标签 |
| M1 | 导入本地音频+字幕，数据库存储 | 列表出现资料，重启仍在 |
| M2 | 基础播放器：播放/暂停/拖动/倍速，后台锁屏 | 能听，锁屏可控 |
| M3 | 字幕同步、双语、高亮滚动、点句跳转 | 像歌词一样跟随 |
| M4 | 单句循环、上/下一句、AB 复读、一键盲听 | 精听核心完整 |
| M5 | 难句/生词收藏，点击回到原位置 | 可积累复习 |
| M6 | 打磨、图标、隐私政策、内测包 | 可发给朋友试用 |
