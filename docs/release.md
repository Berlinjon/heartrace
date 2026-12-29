# 听迹 · HearTrace 内测与发布指南

本文档记录「听迹 · HearTrace」在 Android 与 iOS 平台的签名、打包与内测发布流程。

仓库：[https://github.com/Berlinjon/heartrace](https://github.com/Berlinjon/heartrace)  
官网：[https://heartrace.app](https://heartrace.app)  
包名：Android `applicationId` 与 iOS Bundle Identifier 均为 `com.berlinjon.heartrace`。

当前内置 `sample_en.mp3` 为内测阶段由 ElevenLabs 免费套餐生成，正式商用上架 App Store / Google Play 前需替换为具备商业授权的录音或付费 TTS 版本。

---

## 一、发布前检查清单

1. **同步版本号**：
   - 更新 `pubspec.yaml` 中的 `version: <主版本>.<次版本>.<修订号>+<构建号>`（例如 `1.0.0+1`）。
   - 同步更新 `lib/core/settings/app_settings.dart` 中的 `kAppVersion` 与 `kAppBuildNumber`。
2. **代码质量与测试全绿**：
   ```bash
   flutter pub get
   dart format --output=none --set-exit-if-changed lib test
   flutter analyze
   flutter test
   ```
3. **合规与离线核查**：
   - 新增第三方依赖均已登记至 `docs/licenses.md` 与 `lib/features/settings/open_source_licenses.dart`。
   - 确认隐私政策文案、应用显示名（中文「听迹」、英文「HearTrace」）与双端图标已就绪。

---

## 二、Android 签名与 Release 打包

### 1. 生成上传签名密钥（首次执行）

在项目外部安全目录生成密钥库（切勿提交 `.jks` 文件或密码至 Git）：

```bash
keytool -genkey -v \
  -keystore ~/heartrace-upload-keystore.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias heartrace
```

### 2. 本地固定签名：`android/key.properties` 或环境变量

`android/app/build.gradle.kts` 已支持固定签名。`release` 构建会按以下顺序读取凭据：

1. `android/key.properties`
2. 环境变量 `ANDROID_KEYSTORE_PATH`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`

本地或普通 PR 环境如果没有提供完整签名文件，会安全回退到 debug 签名，因此 `flutter build apk` 与现有 CI 仍可运行。正式分发请务必提供固定签名。

在 `android/` 目录下新建 `key.properties`（该文件以及 `*.jks`、`*.keystore` 已被 `.gitignore` 忽略，切勿提交）：

```properties
storePassword=<你的 keystore 密码>
keyPassword=<你的 key 密码>
keyAlias=heartrace
storeFile=/绝对路径/heartrace-upload-keystore.jks
```

也可以不写 `key.properties`，改为导出上述 4 个环境变量后再执行 `flutter build apk --release`。

### 3. 配置 GitHub Secrets（自动发布签名 APK 前必做）

在仓库 **Settings → Secrets and variables → Actions** 中新增以下 4 个 Secret。缺少任意一项时，`.github/workflows/android-release.yml` 会报错并中止，避免发布错误签名的安装包。

| Secret | 含义 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | keystore 文件的 Base64 内容 |
| `ANDROID_KEYSTORE_PASSWORD` | keystore 密码（`storePassword`） |
| `ANDROID_KEY_ALIAS` | 密钥别名，例如 `heartrace` |
| `ANDROID_KEY_PASSWORD` | key 密码（`keyPassword`） |

生成 Base64（Linux / macOS）：

```bash
base64 -w 0 ~/heartrace-upload-keystore.jks
```

macOS 若没有 `-w` 参数，可改用：

```bash
base64 -i ~/heartrace-upload-keystore.jks | tr -d '\n'
```

将输出完整粘贴到 `ANDROID_KEYSTORE_BASE64`。不要把 keystore、Base64 内容或密码提交进 Git。

### 4. 构建 Release 安装包

- **内测直装 APK**（推荐用于 Pixel 等真机直接安装测试）：
  ```bash
  flutter build apk --release
  # 产物位置：build/app/outputs/flutter-apk/app-release.apk
  ```
- **按 ABI 拆分 APK**（体积更小）：
  ```bash
  flutter build apk --release --split-per-abi
  ```
- **Google Play 上架包（AAB）**：
  ```bash
  flutter build appbundle --release
  # 产物位置：build/app/outputs/bundle/release/app-release.aab
  ```

> **Android 后台播放验证**：真机安装后，播放音频并锁屏，确认状态栏出现媒体通知且锁屏控制可正常暂停/继续。`AndroidManifest.xml` 已内置 `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_MEDIA_PLAYBACK` 与 `WAKE_LOCK` 权限。

### 5. 通过 GitHub Releases 发布直链 APK

`.github/workflows/android-release.yml` 会在签名 Secret 齐全时运行 `flutter test` 与 `flutter build apk --release`，并把产物命名为 `HearTrace-<tag>.apk` 后发布到 GitHub Release。下载地址形如：

`https://github.com/Berlinjon/heartrace/releases/download/v1.0.1/HearTrace-v1.0.1.apk`

发布前先按「一、发布前检查清单」更新版本号，并确认 4 个签名 Secret 已配置。

**方式 A：推送 `v*` tag**

```bash
git checkout main
git pull origin main
git tag v1.0.1
git push origin v1.0.1
```

**方式 B：手动触发 workflow**

1. 打开仓库 **Actions → Android Release APK → Run workflow**。
2. 输入 `tag_name`，例如 `v1.0.1`。
3. 若该 tag 已存在，workflow 会检出对应提交再构建；若尚不存在，会基于当前所选分支构建，并在创建 Release 时把该 tag 指向本次实际构建的 commit。

原有 `.github/workflows/ci.yml` 与 `.github/workflows/android-apk.yml` 保持不变：前者继续做分析和测试，后者继续产出 debug APK artifact。

---

## 三、iOS 真机测试与 TestFlight 发布

### 前置条件

- macOS 环境，已安装最新稳定版 Xcode 与 CocoaPods。
- 拥有 Apple Developer 账号（TestFlight 分发需付费开发者计划）。

### 1. Xcode 工程签名配置

1. 执行 `flutter pub get`，然后用 Xcode 打开工作区：
   ```bash
   open ios/Runner.xcworkspace
   ```
2. 选中左侧 `Runner` target → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**，选择你的 **Team**。
   - 确认 **Bundle Identifier**（例如 `com.berlinjon.heartrace`）在开发者账号下唯一。
   - 确认 **Background Modes** 已包含 **Audio, AirPlay, and Picture in Picture**（仓库内 `ios/Runner/Info.plist` 已配置 `UIBackgroundModes: audio`）。

### 2. 真机安装验证

连接 iPhone 后运行：

```bash
flutter run --release
```

重点验证：
- 从「文件」App 导入音频与 `.srt`/`.vtt`/`.lrc` 字幕正常；
- 锁屏及切后台播放音频不断流，控制中心暂停/继续/进度正常；
- 「资料库」空态点击「加载示例资料」可立刻播放体验。

### 3. 打包并上传 TestFlight

方式 A（命令行构建 IPA + Transporter 上传）：

```bash
flutter build ipa --release
# 产物位置：build/ios/ipa/*.ipa
```

使用 Apple 官方 **Transporter** 应用将生成的 `.ipa` 上传至 App Store Connect。

方式 B（Xcode Organizer 归档上传）：

1. 在 Xcode 顶部设备栏选择 **Any iOS Device (arm64)**。
2. 菜单栏点击 **Product → Archive**。
3. 归档完成后在 Organizer 中点击 **Distribute App → App Store Connect → Upload**。

### 4. 在 App Store Connect 开启 TestFlight

1. 登录 [App Store Connect](https://appstoreconnect.apple.com) 进入对应 App 的 **TestFlight** 标签页。
2. 等待构建版本处理完成，填写「出口合规信息」（本应用纯本地离线且未使用自定义加密，按标准非豁免加密流程勾选即可）。
3. 将构建版本分配给「内部测试组」或提交「外部测试」审核，测试人员通过 TestFlight App 即可安装体验。
