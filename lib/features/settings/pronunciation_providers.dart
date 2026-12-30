import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pronunciation/azure_speech_scorer.dart';
import '../../core/pronunciation/pronunciation_config.dart';
import '../../core/pronunciation/pronunciation_scorer.dart';

/// 底层加密配置存储 Provider（测试中可覆盖为 InMemoryPronunciationConfigStorage）。
final pronunciationConfigStorageProvider = Provider<PronunciationConfigStorage>(
  (ref) => SecurePronunciationConfigStorage(),
);

/// 发音评估配置异步状态管理。
class PronunciationConfigNotifier extends AsyncNotifier<PronunciationConfig> {
  @override
  Future<PronunciationConfig> build() async {
    return ref.read(pronunciationConfigStorageProvider).load();
  }

  Future<void> saveConfig(PronunciationConfig config) async {
    await ref.read(pronunciationConfigStorageProvider).save(config);
    state = AsyncData(config);
  }

  Future<void> clearConfig() async {
    await ref.read(pronunciationConfigStorageProvider).clear();
    state = const AsyncData(PronunciationConfig());
  }
}

final pronunciationConfigProvider =
    AsyncNotifierProvider<PronunciationConfigNotifier, PronunciationConfig>(
      PronunciationConfigNotifier.new,
    );

/// 当前生效的发音评估实现 Provider；配置变化时自动重建并释放旧客户端。
final pronunciationScorerProvider = Provider<PronunciationScorer>((ref) {
  final config =
      ref.watch(pronunciationConfigProvider).asData?.value ??
      const PronunciationConfig();
  final scorer = AzureSpeechScorer(config: config);
  ref.onDispose(scorer.dispose);
  return scorer;
});
