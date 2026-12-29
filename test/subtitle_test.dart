import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/subtitle/subtitle.dart';

void main() {
  test('解析 SRT', () {
    const srt =
        '\uFEFF1\r\n00:00:01,000 --> 00:00:02,500\r\nHello there.\r\n\r\n'
        '2\r\n00:01:03,200 --> 00:01:05,000\r\n<i>How are you?</i>\r\n你好吗？\r\n';
    final cues = parseSubtitle(srt);
    expect(cues.length, 2);
    expect(
      cues[0],
      const SubtitleCue(startMs: 1000, endMs: 2500, text: 'Hello there.'),
    );
    expect(cues[1].startMs, 63200);
    expect(cues[1].text, 'How are you?\n你好吗？');
  });

  test('解析 VTT（省略小时、点分隔毫秒）', () {
    const vtt =
        'WEBVTT\n\n00:01.500 --> 00:03.000\nGood morning.\n\n'
        'cue2\n01:00:00.000 --> 01:00:01.000\nLate one.\n';
    final cues = parseSubtitle(vtt);
    expect(cues.length, 2);
    expect(cues[0].startMs, 1500);
    expect(cues[0].endMs, 3000);
    expect(cues[1].startMs, 3600000);
  });

  test('解析 LRC，结束时间取下一行开始时间', () {
    const lrc = '[ti:demo]\n[00:01.50]First line\n[00:04.00]Second line\n';
    final cues = parseSubtitle(lrc);
    expect(cues.length, 2);
    expect(
      cues[0],
      const SubtitleCue(startMs: 1500, endMs: 4000, text: 'First line'),
    );
    expect(cues[1].startMs, 4000);
  });

  test('单文件双语按汉字拆分', () {
    final cues = parseSubtitle(
      '1\n00:00:01,000 --> 00:00:02,000\nSee you later.\n待会儿见。\n',
    );
    final b = splitBilingual(cues);
    expect(b.single.en, 'See you later.');
    expect(b.single.zh, '待会儿见。');
  });

  test('中英文两个文件按时间重叠合并', () {
    final en = parseSubtitle(
      '1\n00:00:01,000 --> 00:00:03,000\nHi.\n\n2\n00:00:04,000 --> 00:00:06,000\nBye.\n',
    );
    final zh = parseSubtitle(
      '1\n00:00:01,100 --> 00:00:02,900\n你好。\n\n2\n00:00:04,200 --> 00:00:05,800\n再见。\n',
    );
    final b = mergeBilingual(en, zh);
    expect(b[0].zh, '你好。');
    expect(b[1].zh, '再见。');
    expect(b[1].en, 'Bye.');
  });
}
