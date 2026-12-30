import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 常用支持 Azure Speech 发音评估的区域标识。
const List<String> kCommonAzureSpeechRegions = [
  'eastus',
  'westus',
  'eastasia',
  'southeastasia',
  'westeurope',
  'japaneast',
];

/// 发音评估服务配置（BYOK，全部仅存本机加密存储）。
class PronunciationConfig {
  const PronunciationConfig({
    this.enabled = false,
    this.azureKey = '',
    this.azureRegion = 'eastus',
    this.locale = 'en-US',
  });

  final bool enabled;
  final String azureKey;
  final String azureRegion;
  final String locale;

  String get normalizedKey => azureKey.trim();

  String get normalizedRegion => azureRegion.trim().toLowerCase();

  String get normalizedLocale => locale.trim().isEmpty ? 'en-US' : locale.trim();

  /// 是否已填完必要凭证。
  bool get hasCredentials =>
      normalizedKey.isNotEmpty && normalizedRegion.isNotEmpty;

  /// 是否处于可发起评分的状态。
  bool get isReady => enabled && hasCredentials;

  PronunciationConfig copyWith({
    bool? enabled,
    String? azureKey,
    String? azureRegion,
    String? locale,
  }) {
    return PronunciationConfig(
      enabled: enabled ?? this.enabled,
      azureKey: azureKey ?? this.azureKey,
      azureRegion: azureRegion ?? this.azureRegion,
      locale: locale ?? this.locale,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PronunciationConfig &&
      other.enabled == enabled &&
      other.azureKey == azureKey &&
      other.azureRegion == azureRegion &&
      other.locale == locale;

  @override
  int get hashCode => Object.hash(enabled, azureKey, azureRegion, locale);
}

/// 发音评估配置存储抽象接口。
abstract class PronunciationConfigStorage {
  Future<PronunciationConfig> load();

  Future<void> save(PronunciationConfig config);

  Future<void> clear();
}

/// 基于系统加密存储（Keychain / Android Keystore）的配置实现。
class SecurePronunciationConfigStorage implements PronunciationConfigStorage {
  SecurePronunciationConfigStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _enabledKey = 'pronunciation_enabled';
  static const _azureKeyKey = 'pronunciation_azure_key';
  static const _azureRegionKey = 'pronunciation_azure_region';
  static const _localeKey = 'pronunciation_locale';

  @override
  Future<PronunciationConfig> load() async {
    final enabledRaw = await _storage.read(key: _enabledKey);
    final key = await _storage.read(key: _azureKeyKey) ?? '';
    final region = await _storage.read(key: _azureRegionKey) ?? 'eastus';
    final locale = await _storage.read(key: _localeKey) ?? 'en-US';
    return PronunciationConfig(
      enabled: enabledRaw == 'true',
      azureKey: key,
      azureRegion: region.isEmpty ? 'eastus' : region,
      locale: locale.isEmpty ? 'en-US' : locale,
    );
  }

  @override
  Future<void> save(PronunciationConfig config) async {
    await _storage.write(
      key: _enabledKey,
      value: config.enabled ? 'true' : 'false',
    );
    await _storage.write(key: _azureKeyKey, value: config.normalizedKey);
    await _storage.write(key: _azureRegionKey, value: config.normalizedRegion);
    await _storage.write(key: _localeKey, value: config.normalizedLocale);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _enabledKey);
    await _storage.delete(key: _azureKeyKey);
    await _storage.delete(key: _azureRegionKey);
    await _storage.delete(key: _localeKey);
  }
}

/// 内存配置存储（供单元测试与降级环境使用）。
class InMemoryPronunciationConfigStorage implements PronunciationConfigStorage {
  InMemoryPronunciationConfigStorage([
    PronunciationConfig initial = const PronunciationConfig(),
  ]) : _current = initial;

  PronunciationConfig _current;

  @override
  Future<PronunciationConfig> load() async => _current;

  @override
  Future<void> save(PronunciationConfig config) async {
    _current = config;
  }

  @override
  Future<void> clear() async {
    _current = const PronunciationConfig();
  }
}
