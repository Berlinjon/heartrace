import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import '../../core/database/app_database.dart';
import '../../core/subtitle/subtitle.dart';

/// 新手入门示例资料标题。
const String kSampleMaterialTitle = '示例：英语精听入门';

/// 100% 原创的双语示例字幕（每句 4 秒，共 24 秒），涵盖播放、单句循环、AB 复读、盲听与收藏引导。
const List<BilingualCue> kSampleBilingualCues = [
  BilingualCue(
    startMs: 0,
    endMs: 4000,
    en: 'Welcome to Tingjian, your offline English listening partner.',
    zh: '欢迎来到听见，你的纯本地英语精听伙伴。',
  ),
  BilingualCue(
    startMs: 4000,
    endMs: 8000,
    en: 'Tap any sentence to jump straight to its exact moment.',
    zh: '点击任意一句字幕，即可精准跳转到对应位置播放。',
  ),
  BilingualCue(
    startMs: 8000,
    endMs: 12000,
    en: 'Turn on single-sentence loop to sharpen pronunciation and rhythm.',
    zh: '开启单句循环，反复打磨发音细节与语调韵律。',
  ),
  BilingualCue(
    startMs: 12000,
    endMs: 16000,
    en: 'Use A-B repeat to practice tricky phrases at your own pace.',
    zh: '使用 AB 复读，按自己的节奏攻克难听懂的词组。',
  ),
  BilingualCue(
    startMs: 16000,
    endMs: 20000,
    en: 'Switch to blind listening anytime, then peek back in one tap.',
    zh: '随时切换盲听模式，听不清时一键偷看字幕。',
  ),
  BilingualCue(
    startMs: 20000,
    endMs: 24000,
    en: 'Star tough sentences or save new words with full context.',
    zh: '星标收藏难句，或点选生词连同原句语境一起复习。',
  ),
];

/// 用纯 Dart 合成 16-bit PCM 单声道 WAV 示例音频（免版权、离线即用）。
/// 按 6 句字幕节奏生成温和的五声音阶乐句，方便体验字幕同步、倍速、循环与复读。
Uint8List buildSampleWavBytes({
  int sampleRate = 16000,
  int durationSeconds = 24,
}) {
  const numChannels = 1;
  const bitsPerSample = 16;
  final totalSamples = sampleRate * durationSeconds;
  final dataByteLength = totalSamples * numChannels * (bitsPerSample ~/ 8);
  final bytes = ByteData(44 + dataByteLength);

  // RIFF / WAVE 标准头部
  void writeAscii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataByteLength, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // PCM fmt chunk 长度
  bytes.setUint16(20, 1, Endian.little); // PCM 编码格式
  bytes.setUint16(22, numChannels, Endian.little);
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(
    28,
    sampleRate * numChannels * (bitsPerSample ~/ 8),
    Endian.little,
  );
  bytes.setUint16(32, numChannels * (bitsPerSample ~/ 8), Endian.little);
  bytes.setUint16(34, bitsPerSample, Endian.little);
  writeAscii(36, 'data');
  bytes.setUint32(40, dataByteLength, Endian.little);

  // 每 4 秒对应一句字幕，内部安排 3 个轻柔音符（每音符约 1.15 秒，句尾留 0.55 秒呼吸停顿）。
  const phraseNotesHz = <List<double>>[
    [261.63, 329.63, 392.00], // C4 E4 G4
    [293.66, 392.00, 440.00], // D4 G4 A4
    [329.63, 392.00, 523.25], // E4 G4 C5
    [392.00, 440.00, 329.63], // G4 A4 E4
    [329.63, 293.66, 392.00], // E4 D4 G4
    [392.00, 440.00, 523.25], // G4 A4 C5
  ];

  const twoPi = 2.0 * math.pi;
  const maxAmplitude = 6200.0; // 温和音量，避免刺耳

  for (var i = 0; i < totalSamples; i++) {
    final t = i / sampleRate;
    final phraseIdx = (t ~/ 4).clamp(0, phraseNotesHz.length - 1);
    final phraseLocalT = t - phraseIdx * 4.0;

    double sample = 0.0;
    if (phraseLocalT < 3.45) {
      final noteIdx = (phraseLocalT ~/ 1.15).clamp(0, 2);
      final noteLocalT = phraseLocalT - noteIdx * 1.15;
      const noteLen = 1.05;
      if (noteLocalT < noteLen) {
        final freq = phraseNotesHz[phraseIdx][noteIdx];
        // 平滑淡入与自然衰减包络
        final attack = noteLocalT < 0.04 ? noteLocalT / 0.04 : 1.0;
        final release = noteLocalT > noteLen - 0.12
            ? ((noteLen - noteLocalT) / 0.12).clamp(0.0, 1.0)
            : 1.0;
        final decay = math.exp(-2.2 * noteLocalT);
        final env = attack * release * decay;
        final fundamental = math.sin(twoPi * freq * noteLocalT);
        final harmonic = 0.25 * math.sin(twoPi * freq * 2.0 * noteLocalT);
        sample = (fundamental + harmonic) * env * maxAmplitude;
      }
    }

    final pcm = sample.round().clamp(-32768, 32767);
    bytes.setInt16(44 + i * 2, pcm, Endian.little);
  }

  return bytes.buffer.asUint8List();
}

/// 一键写入内置示例资料到本地目录与数据库，供新用户快速体验全部精听功能。
class SampleDataService {
  SampleDataService({required this.db, required this.docsDir});

  final AppDatabase db;
  final Directory docsDir;

  Future<int> installSampleMaterial() async {
    final folder = 'media/sample_${DateTime.now().microsecondsSinceEpoch}';
    final dir = Directory(p.join(docsDir.path, folder));
    await dir.create(recursive: true);

    try {
      const fileName = 'audio.wav';
      final audioFile = File(p.join(dir.path, fileName));
      await audioFile.writeAsBytes(buildSampleWavBytes(), flush: true);

      return await db.insertMediaWithLines(
        title: kSampleMaterialTitle,
        audioRelPath: '$folder/$fileName',
        lines: (mediaId) => [
          for (var i = 0; i < kSampleBilingualCues.length; i++)
            SubtitleLinesCompanion.insert(
              mediaId: mediaId,
              idx: i,
              startMs: kSampleBilingualCues[i].startMs,
              endMs: kSampleBilingualCues[i].endMs,
              en: Value(kSampleBilingualCues[i].en),
              zh: Value(kSampleBilingualCues[i].zh),
            ),
        ],
      );
    } catch (_) {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  }
}
