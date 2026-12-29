import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:heartrace/core/audio/playback_storage.dart';
import 'package:heartrace/core/subtitle/subtitle_sync.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('每条音频的播放进度独立保存、读取与删除', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = SharedPreferencesPlaybackStorage(prefs);

    expect(await storage.loadPosition(1), Duration.zero);

    await storage.savePosition(1, const Duration(seconds: 42));
    await storage.savePosition(2, const Duration(minutes: 3, seconds: 15));

    expect(await storage.loadPosition(1), const Duration(seconds: 42));
    expect(
      await storage.loadPosition(2),
      const Duration(minutes: 3, seconds: 15),
    );

    await storage.removePosition(1);
    expect(await storage.loadPosition(1), Duration.zero);
    expect(
      await storage.loadPosition(2),
      const Duration(minutes: 3, seconds: 15),
    );
  });

  test('负数进度归零保存，倍速持久化并限制在合法范围', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = SharedPreferencesPlaybackStorage(prefs);

    await storage.savePosition(7, const Duration(seconds: -3));
    expect(await storage.loadPosition(7), Duration.zero);

    expect(await storage.loadSpeed(), 1.0);
    await storage.saveSpeed(1.5);
    expect(await storage.loadSpeed(), 1.5);

    await storage.saveSpeed(3.0);
    expect(await storage.loadSpeed(), 2.0);
  });

  test('字幕显示模式默认双语并支持持久化读写', () async {
    final prefs = await SharedPreferences.getInstance();
    final storage = SharedPreferencesPlaybackStorage(prefs);

    expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.bilingual);

    await storage.saveSubtitleMode(SubtitleDisplayMode.englishOnly);
    expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.englishOnly);

    await storage.saveSubtitleMode(SubtitleDisplayMode.hidden);
    expect(await storage.loadSubtitleMode(), SubtitleDisplayMode.hidden);
  });
}
