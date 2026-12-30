import 'package:material_ui/material_ui.dart';

/// 隐私政策页面：清晰说明纯本地离线运行原则，不上传任何音频与个人数据。
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('隐私政策')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.verified_user_outlined, color: colors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '「听迹 · HearTrace」默认是一款纯本地离线运行的英语精听工具，不设账号，也不向 HearTrace 服务器上传您的音频、字幕或个人数据。仅在您主动开启并配置自带 Key（BYOK）发音评估时，单句跟读录音才会直连发送至您指定的第三方语音服务。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _PolicySection(
            title: '1. 默认纯本地离线运行',
            body: '本应用无需注册登录，不设云端账号体系，不接入第三方广告或行为统计 SDK。导入音频、字幕同步、单句循环、AB 复读、跟读录音与原声对比均在您的设备本地离线完成。仅在您主动点击「检查更新」时，应用会向 GitHub 请求最新发布信息，不会附带音频、字幕或个人数据。',
          ),
          const _PolicySection(
            title: '2. 可选 BYOK 发音评估与音频直连',
            body: '如果您主动在「设置 → AI 发音评估」中填入自己的第三方服务凭证（如 Azure Speech Key 与区域）并开启开关，您的 Key 仅加密保存在本机系统安全存储（Keychain / Keystore）中。仅当您手动触发评分时，当前跟读的临时音频片段与对应字幕文本才会直接发送至您指定的第三方语音服务接口，不经过 HearTrace 服务器。未开启时不会产生任何音频网络请求。',
          ),
          const _PolicySection(
            title: '3. 您的音频与学习数据',
            body: '您导入的音频与字幕文件、播放进度、倍速与字幕偏好，以及收藏的生词、难句、自定义笔记和历史评分记录，均仅保存在本机应用沙盒目录中。',
          ),
          const _PolicySection(
            title: '4. 系统权限用途说明',
            body:
                '• 文件选择权限：仅在您主动点击「导入」时读取所选音频或字幕文件并复制到应用本地目录。\n'
                '• 麦克风录音权限：仅在您主动发起跟读录音时使用，用于本地原声对比，以及在您主动开启 BYOK 发音评估时生成待评分录音片段。\n'
                '• 后台音频播放权限：仅用于锁屏或切换应用后继续播放精听音频，并支持锁屏媒体控制。\n'
                '• 网络访问权限：仅用于您主动检查更新、打开下载页，以及在您主动开启 BYOK 发音评估时直连您配置的语音服务接口。',
          ),
          const _PolicySection(
            title: '5. 数据管理与清除',
            body: '您随时可以在「资料库」中左滑删除任意音频，在「收藏」中删除任意生词与难句，或在「设置 → AI 发音评估」中一键清除已保存的 API Key。卸载应用时，系统会自动彻底清除应用沙盒内的全部本地数据。',
          ),
        ],
      ),
    );
  }
}

class _PolicySection extends StatelessWidget {
  const _PolicySection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
