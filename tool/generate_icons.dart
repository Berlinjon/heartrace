import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 100% 原创「听迹 · HearTrace」应用图标生成器（纯 Dart 零第三方依赖）。
///
/// 视觉设计：
/// - 底色：品牌深青绿细腻渐变（#358B77 → #1C5B4D）
/// - 主体：居中极简白色聆听弧 + 五柱平衡声波，象征专注精听与清晰反馈
/// - 输出：
///   1. iOS 全尺寸 AppIcon（15 张，纯不透明 RGB，符合 App Store 无透明通道要求）
///   2. Android 经典 mipmap-*dpi/ic_launcher.png（5 张，圆角矩形 + 抗锯齿透明外缘）
///   3. Android Adaptive Icon 前景图 drawable-nodpi/ic_launcher_foreground.png（432×432）
void main() {
  const iosDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  const iosTargets = <String, int>{
    'Icon-App-20x20@1x.png': 20,
    'Icon-App-20x20@2x.png': 40,
    'Icon-App-20x20@3x.png': 60,
    'Icon-App-29x29@1x.png': 29,
    'Icon-App-29x29@2x.png': 58,
    'Icon-App-29x29@3x.png': 87,
    'Icon-App-40x40@1x.png': 40,
    'Icon-App-40x40@2x.png': 80,
    'Icon-App-40x40@3x.png': 120,
    'Icon-App-60x60@2x.png': 120,
    'Icon-App-60x60@3x.png': 180,
    'Icon-App-76x76@1x.png': 76,
    'Icon-App-76x76@2x.png': 152,
    'Icon-App-83.5x83.5@2x.png': 167,
    'Icon-App-1024x1024@1x.png': 1024,
  };

  for (final entry in iosTargets.entries) {
    final size = entry.value;
    final png = _encodePngRgb(size, size, _renderFullBleedRgb(size));
    File('$iosDir/${entry.key}').writeAsBytesSync(png);
  }

  const androidTargets = <String, int>{
    'android/app/src/main/res/mipmap-mdpi/ic_launcher.png': 48,
    'android/app/src/main/res/mipmap-hdpi/ic_launcher.png': 72,
    'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png': 96,
    'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png': 144,
    'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png': 192,
  };

  for (final entry in androidTargets.entries) {
    final size = entry.value;
    final png = _encodePngRgba(size, size, _renderAndroidLegacyRgba(size));
    File(entry.key).writeAsBytesSync(png);
  }

  final fgFile = File(
    'android/app/src/main/res/drawable-nodpi/ic_launcher_foreground.png',
  );
  fgFile.parent.createSync(recursive: true);
  fgFile.writeAsBytesSync(
    _encodePngRgba(432, 432, _renderAdaptiveForegroundRgba(432)),
  );

  stdout.writeln(
    '已生成 ${iosTargets.length} 张 iOS 图标、${androidTargets.length} 张 Android 经典图标及自适应前景图。',
  );
}

/// 评估归一化坐标 `(nx, ny) ∈ [-1, 1]²` 处的前景「声波 + 聆听弧」覆盖度 `[0, 1]`。
double _glyphCoverage(double nx, double ny, double aa) {
  // 1) 上半部优雅耳机/聆听圆弧（围绕声波上方开口）
  const arcCenterY = 0.04;
  const arcRadius = 0.56;
  const arcHalfStroke = 0.055;
  final dx = nx;
  final dy = ny - arcCenterY;
  final dist = math.sqrt(dx * dx + dy * dy);

  // 仅保留上半圆弧（圆弧端点落在 y = arcCenterY 附近并做圆帽封口）
  double arcSdf;
  if (dy <= 0.02) {
    arcSdf = (dist - arcRadius).abs() - arcHalfStroke;
  } else {
    final leftCap = math.sqrt(
      (nx + arcRadius) * (nx + arcRadius) + (dy - 0.02) * (dy - 0.02),
    );
    final rightCap = math.sqrt(
      (nx - arcRadius) * (nx - arcRadius) + (dy - 0.02) * (dy - 0.02),
    );
    arcSdf = math.min(leftCap, rightCap) - arcHalfStroke;
  }

  // 2) 五条对称圆角声波柱（中轴略高，呈现语音节奏感）
  const bars = <(double cx, double halfH, double halfW)>[
    (-0.34, 0.14, 0.046),
    (-0.17, 0.24, 0.048),
    (0.00, 0.33, 0.052),
    (0.17, 0.24, 0.048),
    (0.34, 0.14, 0.046),
  ];
  const barCenterY = 0.14;

  var sdf = arcSdf;
  for (final (cx, halfH, halfW) in bars) {
    final barSdf = _capsuleSdf(nx - cx, ny - barCenterY, halfH, halfW);
    if (barSdf < sdf) sdf = barSdf;
  }

  return _smoothCoverage(sdf, aa);
}

/// 垂直胶囊体（圆角竖条）有符号距离场。
double _capsuleSdf(double x, double y, double halfHeight, double radius) {
  final innerHalf = math.max(0.0, halfHeight - radius);
  final clampedY = y.clamp(-innerHalf, innerHalf);
  final dy = y - clampedY;
  return math.sqrt(x * x + dy * dy) - radius;
}

/// 圆角矩形有符号距离场（以原点为中心）。
double _roundedBoxSdf(double x, double y, double halfSize, double radius) {
  final qx = x.abs() - (halfSize - radius);
  final qy = y.abs() - (halfSize - radius);
  final out = math.sqrt(
    math.pow(math.max(qx, 0), 2) + math.pow(math.max(qy, 0), 2),
  );
  final inside = math.min(math.max(qx, qy), 0.0);
  return out + inside - radius;
}

double _smoothCoverage(double sdf, double aa) {
  final t = ((aa - sdf) / (2.0 * aa)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

(int r, int g, int b) _backgroundColor(double nx, double ny) {
  // 从左上清新青绿 (#399680) 过渡至右下沉稳墨绿 (#1B5B4D)，叠加微弱中心径向提亮。
  final diag = ((nx + ny + 2.0) / 4.0).clamp(0.0, 1.0);
  final radial = (1.0 - math.sqrt(nx * nx + ny * ny) * 0.65).clamp(0.0, 1.0);

  final baseR = 57.0 * (1.0 - diag) + 27.0 * diag + radial * 10.0;
  final baseG = 150.0 * (1.0 - diag) + 91.0 * diag + radial * 14.0;
  final baseB = 128.0 * (1.0 - diag) + 77.0 * diag + radial * 10.0;

  return (
    baseR.round().clamp(0, 255),
    baseG.round().clamp(0, 255),
    baseB.round().clamp(0, 255),
  );
}

/// iOS 图标：满画幅不透明 RGB（无透明通道）。
Uint8List _renderFullBleedRgb(int size) {
  final out = Uint8List(size * size * 3);
  final aa = 2.2 / size;
  var ptr = 0;

  for (var y = 0; y < size; y++) {
    final ny = ((y + 0.5) / size) * 2.0 - 1.0;
    for (var x = 0; x < size; x++) {
      final nx = ((x + 0.5) / size) * 2.0 - 1.0;
      final (bgR, bgG, bgB) = _backgroundColor(nx, ny);
      final glyph = _glyphCoverage(nx, ny, aa);
      // 柔和的米白色图形（#F7FBFA），避免刺眼纯白与青绿产生视觉毛边。
      final r = (bgR * (1.0 - glyph) + 247.0 * glyph).round().clamp(0, 255);
      final g = (bgG * (1.0 - glyph) + 251.0 * glyph).round().clamp(0, 255);
      final b = (bgB * (1.0 - glyph) + 250.0 * glyph).round().clamp(0, 255);
      out[ptr++] = r;
      out[ptr++] = g;
      out[ptr++] = b;
    }
  }
  return out;
}

/// Android 经典图标：带平滑圆角与 4% 呼吸边距的 RGBA 图像。
Uint8List _renderAndroidLegacyRgba(int size) {
  final out = Uint8List(size * size * 4);
  final aa = 2.4 / size;
  var ptr = 0;

  for (var y = 0; y < size; y++) {
    final ny = ((y + 0.5) / size) * 2.0 - 1.0;
    for (var x = 0; x < size; x++) {
      final nx = ((x + 0.5) / size) * 2.0 - 1.0;
      final maskSdf = _roundedBoxSdf(nx, ny, 0.92, 0.24);
      final maskAlpha = _smoothCoverage(maskSdf, aa);
      if (maskAlpha <= 0.0) {
        out[ptr++] = 0;
        out[ptr++] = 0;
        out[ptr++] = 0;
        out[ptr++] = 0;
        continue;
      }
      final (bgR, bgG, bgB) = _backgroundColor(nx, ny);
      final glyph = _glyphCoverage(nx / 0.92, ny / 0.92, aa / 0.92);
      out[ptr++] = (bgR * (1.0 - glyph) + 247.0 * glyph).round().clamp(0, 255);
      out[ptr++] = (bgG * (1.0 - glyph) + 251.0 * glyph).round().clamp(0, 255);
      out[ptr++] = (bgB * (1.0 - glyph) + 250.0 * glyph).round().clamp(0, 255);
      out[ptr++] = (maskAlpha * 255.0).round().clamp(0, 255);
    }
  }
  return out;
}

/// Android Adaptive Icon 前景层（108dp 画布，图形严格落在中心 66dp 安全区内）。
Uint8List _renderAdaptiveForegroundRgba(int size) {
  final out = Uint8List(size * size * 4);
  const safeScale = 0.62;
  final aa = 2.4 / (size * safeScale);
  var ptr = 0;

  for (var y = 0; y < size; y++) {
    final ny = (((y + 0.5) / size) * 2.0 - 1.0) / safeScale;
    for (var x = 0; x < size; x++) {
      final nx = (((x + 0.5) / size) * 2.0 - 1.0) / safeScale;
      final glyph = _glyphCoverage(nx, ny, aa);
      out[ptr++] = 247;
      out[ptr++] = 251;
      out[ptr++] = 250;
      out[ptr++] = (glyph * 255.0).round().clamp(0, 255);
    }
  }
  return out;
}

Uint8List _encodePngRgb(int width, int height, Uint8List rgb) =>
    _encodePng(width, height, rgb, colorType: 2, bytesPerPixel: 3);

Uint8List _encodePngRgba(int width, int height, Uint8List rgba) =>
    _encodePng(width, height, rgba, colorType: 6, bytesPerPixel: 4);

Uint8List _encodePng(
  int width,
  int height,
  Uint8List pixels, {
  required int colorType,
  required int bytesPerPixel,
}) {
  final raw = BytesBuilder(copy: false);
  final stride = width * bytesPerPixel;
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // PNG filter type 0 (None)
    raw.add(pixels.sublist(y * stride, (y + 1) * stride));
  }
  final compressed = zlib.encode(raw.takeBytes());

  final png = BytesBuilder(copy: false);
  // PNG 文件头签名
  png.add(const [137, 80, 78, 71, 13, 10, 26, 10]);

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth = 8
    ..setUint8(9, colorType)
    ..setUint8(10, 0) // compression
    ..setUint8(11, 0) // filter
    ..setUint8(12, 0); // interlace
  _writeChunk(png, 'IHDR', ihdr.buffer.asUint8List());
  _writeChunk(png, 'IDAT', Uint8List.fromList(compressed));
  _writeChunk(png, 'IEND', Uint8List(0));
  return png.takeBytes();
}

void _writeChunk(BytesBuilder out, String type, Uint8List data) {
  final len = ByteData(4)..setUint32(0, data.length);
  final typeBytes = Uint8List.fromList(type.codeUnits);
  final crcInput = BytesBuilder(copy: false)
    ..add(typeBytes)
    ..add(data);
  final crc = ByteData(4)..setUint32(0, _crc32(crcInput.takeBytes()));

  out
    ..add(len.buffer.asUint8List())
    ..add(typeBytes)
    ..add(data)
    ..add(crc.buffer.asUint8List());
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c;
});

int _crc32(Uint8List bytes) {
  var c = 0xffffffff;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) & 0xffffffff;
}
