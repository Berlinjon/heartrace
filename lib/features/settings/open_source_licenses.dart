/// 第三方开源依赖登记项（与 docs/licenses.md 保持同步）。
class OpenSourceLicenseItem {
  const OpenSourceLicenseItem({
    required this.name,
    required this.purpose,
    required this.license,
  });

  final String name;
  final String purpose;
  final String license;
}

/// 本应用使用的第三方开源组件清单（全部为 MIT / BSD-3-Clause 可商用许可证）。
const List<OpenSourceLicenseItem> kOpenSourceLicenses = [
  OpenSourceLicenseItem(
    name: 'flutter_riverpod',
    purpose: '状态管理',
    license: 'MIT',
  ),
  OpenSourceLicenseItem(
    name: 'go_router',
    purpose: '页面路由导航',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'material_ui',
    purpose: 'Material 组件（Flutter 官方）',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'drift / drift_flutter',
    purpose: '本地 SQLite 数据库',
    license: 'MIT',
  ),
  OpenSourceLicenseItem(
    name: 'drift_dev / build_runner',
    purpose: '数据库代码生成（仅开发期）',
    license: 'MIT / BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'path_provider',
    purpose: '获取应用本地文档目录',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'file_picker',
    purpose: '选择本地音频与字幕文件',
    license: 'MIT',
  ),
  OpenSourceLicenseItem(
    name: 'path',
    purpose: '跨平台路径处理',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(name: 'just_audio', purpose: '音频播放引擎', license: 'MIT'),
  OpenSourceLicenseItem(
    name: 'audio_service',
    purpose: '后台播放与锁屏媒体控制',
    license: 'MIT',
  ),
  OpenSourceLicenseItem(
    name: 'audio_session',
    purpose: '音频焦点与系统中断管理',
    license: 'MIT',
  ),
  OpenSourceLicenseItem(
    name: 'shared_preferences',
    purpose: '播放进度与偏好设置本地存储',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'url_launcher',
    purpose: '在系统浏览器中打开更新下载链接',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'record',
    purpose: '跟读录音（输出 16kHz 单声道 PCM WAV）',
    license: 'BSD-3-Clause',
  ),
  OpenSourceLicenseItem(
    name: 'flutter_secure_storage',
    purpose: '加密保存用户自定义的发音评估 API Key',
    license: 'BSD-3-Clause',
  ),
];
