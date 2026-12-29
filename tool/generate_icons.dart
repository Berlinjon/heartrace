import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 从定稿源文件导出「听迹 · HearTrace」全套 App 图标（纯 Dart，零第三方依赖）。
///
/// 源文件：
/// - `assets/icon/heartrace_icon.png`：1024×1024 RGB 满出血直角主图
/// - `assets/icon/heartrace_icon.svg`：Android 自适应图标前景矢量
///
/// 输出：
/// 1. iOS 全尺寸 AppIcon（无透明通道 RGB，Lanczos 缩放）
/// 2. Android 经典 mipmap-*/ic_launcher.png
///
/// 自适应前景 `drawable-nodpi/ic_launcher_foreground.png` 由定稿 SVG 渲染，
/// 以保证 Pixel 圆形 / 圆角方形遮罩下图形居中且边缘锐利。
void main() {
  final pngFile = File('assets/icon/heartrace_icon.png');
  final svgFile = File('assets/icon/heartrace_icon.svg');
  if (!pngFile.existsSync() || !svgFile.existsSync()) {
    stderr.writeln(
      '缺少定稿源文件 assets/icon/heartrace_icon.png 或 heartrace_icon.svg',
    );
    exitCode = 1;
    return;
  }

  final master = decodePng(pngFile.readAsBytesSync());
  if (master.width != 1024 || master.height != 1024 || master.hasAlpha) {
    stderr.writeln('主图必须是 1024×1024 且无透明通道的 PNG');
    exitCode = 1;
    return;
  }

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
    final out = File('$iosDir/${entry.key}');
    if (entry.value == 1024) {
      out.writeAsBytesSync(pngFile.readAsBytesSync());
      continue;
    }
    out.writeAsBytesSync(
      encodePngRgb(master.resizeLanczos(entry.value, entry.value)),
    );
  }

  const androidTargets = <String, int>{
    'android/app/src/main/res/mipmap-mdpi/ic_launcher.png': 48,
    'android/app/src/main/res/mipmap-hdpi/ic_launcher.png': 72,
    'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png': 96,
    'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png': 144,
    'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png': 192,
  };
  for (final entry in androidTargets.entries) {
    File(entry.key).writeAsBytesSync(
      encodePngRgb(master.resizeLanczos(entry.value, entry.value)),
    );
  }

  stdout.writeln(
    '已从定稿 PNG 导出 ${iosTargets.length} 张 iOS 图标、'
    '${androidTargets.length} 张 Android 经典图标。'
    '自适应前景请继续使用由 ${svgFile.path} 渲染的现有文件。',
  );
}

class RasterImage {
  RasterImage(this.width, this.height, this.rgba, {required this.hasAlpha});

  final int width;
  final int height;
  final Uint8List rgba;
  final bool hasAlpha;

  RasterImage resizeLanczos(int outW, int outH) {
    if (outW == width && outH == height) {
      return RasterImage(
        width,
        height,
        Uint8List.fromList(rgba),
        hasAlpha: hasAlpha,
      );
    }
    final out = Uint8List(outW * outH * 4);
    final scaleX = width / outW;
    final scaleY = height / outH;
    final filterScaleX = math.max(1.0, scaleX);
    final filterScaleY = math.max(1.0, scaleY);
    const a = 3.0;

    for (var y = 0; y < outH; y++) {
      final srcY = (y + 0.5) * scaleY - 0.5;
      final yMin = math.max(0, (srcY - a * filterScaleY).floor());
      final yMax = math.min(height - 1, (srcY + a * filterScaleY).ceil());
      for (var x = 0; x < outW; x++) {
        final srcX = (x + 0.5) * scaleX - 0.5;
        final xMin = math.max(0, (srcX - a * filterScaleX).floor());
        final xMax = math.min(width - 1, (srcX + a * filterScaleX).ceil());

        var r = 0.0, g = 0.0, b = 0.0, al = 0.0, wSum = 0.0;
        for (var iy = yMin; iy <= yMax; iy++) {
          final wy = _lanczos((srcY - iy) / filterScaleY, a);
          if (wy == 0) continue;
          for (var ix = xMin; ix <= xMax; ix++) {
            final wx = _lanczos((srcX - ix) / filterScaleX, a);
            final w = wx * wy;
            if (w == 0) continue;
            final i = (iy * width + ix) * 4;
            r += rgba[i] * w;
            g += rgba[i + 1] * w;
            b += rgba[i + 2] * w;
            al += rgba[i + 3] * w;
            wSum += w;
          }
        }
        final o = (y * outW + x) * 4;
        if (wSum == 0) {
          out[o + 3] = hasAlpha ? 0 : 255;
          continue;
        }
        out[o] = (r / wSum).round().clamp(0, 255);
        out[o + 1] = (g / wSum).round().clamp(0, 255);
        out[o + 2] = (b / wSum).round().clamp(0, 255);
        out[o + 3] = hasAlpha ? (al / wSum).round().clamp(0, 255) : 255;
      }
    }
    return RasterImage(outW, outH, out, hasAlpha: hasAlpha);
  }
}

double _lanczos(double x, double a) {
  final ax = x.abs();
  if (ax < 1e-8) return 1;
  if (ax >= a) return 0;
  final pix = math.pi * x;
  return (math.sin(pix) / pix) * (math.sin(pix / a) / (pix / a));
}

RasterImage decodePng(Uint8List bytes) {
  if (bytes.length < 8 ||
      bytes[0] != 137 ||
      bytes[1] != 80 ||
      bytes[2] != 78 ||
      bytes[3] != 71) {
    throw const FormatException('不是 PNG 文件');
  }
  var offset = 8;
  int? width;
  int? height;
  int? colorType;
  final idat = BytesBuilder(copy: false);
  while (offset + 8 <= bytes.length) {
    final len = ByteData.sublistView(bytes, offset, offset + 4).getUint32(0);
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    final start = offset + 8;
    final end = start + len;
    if (end + 4 > bytes.length) break;
    final chunk = bytes.sublist(start, end);
    if (type == 'IHDR') {
      final bd = ByteData.sublistView(chunk);
      width = bd.getUint32(0);
      height = bd.getUint32(4);
      final bitDepth = chunk[8];
      colorType = chunk[9];
      if (bitDepth != 8 || (colorType != 2 && colorType != 6)) {
        throw FormatException('仅支持 8-bit RGB/RGBA PNG，实际 colorType=$colorType');
      }
    } else if (type == 'IDAT') {
      idat.add(chunk);
    } else if (type == 'IEND') {
      break;
    }
    offset = end + 4;
  }
  if (width == null || height == null || colorType == null) {
    throw const FormatException('PNG 缺少 IHDR');
  }
  final raw = Uint8List.fromList(zlib.decode(idat.takeBytes()));
  final bpp = colorType == 6 ? 4 : 3;
  final stride = width * bpp;
  final rgba = Uint8List(width * height * 4);
  var src = 0;
  final prev = Uint8List(stride);
  final row = Uint8List(stride);
  for (var y = 0; y < height; y++) {
    final filter = raw[src++];
    row.setRange(0, stride, raw, src);
    src += stride;
    _unfilter(filter, row, prev, bpp);
    for (var x = 0; x < width; x++) {
      final i = x * bpp;
      final o = (y * width + x) * 4;
      rgba[o] = row[i];
      rgba[o + 1] = row[i + 1];
      rgba[o + 2] = row[i + 2];
      rgba[o + 3] = bpp == 4 ? row[i + 3] : 255;
    }
    prev.setAll(0, row);
  }
  return RasterImage(width, height, rgba, hasAlpha: colorType == 6);
}

void _unfilter(int filter, Uint8List row, Uint8List prev, int bpp) {
  switch (filter) {
    case 0:
      return;
    case 1:
      for (var i = bpp; i < row.length; i++) {
        row[i] = (row[i] + row[i - bpp]) & 0xff;
      }
    case 2:
      for (var i = 0; i < row.length; i++) {
        row[i] = (row[i] + prev[i]) & 0xff;
      }
    case 3:
      for (var i = 0; i < row.length; i++) {
        final left = i >= bpp ? row[i - bpp] : 0;
        row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xff;
      }
    case 4:
      for (var i = 0; i < row.length; i++) {
        final a = i >= bpp ? row[i - bpp] : 0;
        final b = prev[i];
        final c = i >= bpp ? prev[i - bpp] : 0;
        row[i] = (row[i] + _paeth(a, b, c)) & 0xff;
      }
    default:
      throw FormatException('未知 PNG filter $filter');
  }
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List encodePngRgb(RasterImage image) {
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < image.height; y++) {
    raw.addByte(0);
    for (var x = 0; x < image.width; x++) {
      final i = (y * image.width + x) * 4;
      raw.addByte(image.rgba[i]);
      raw.addByte(image.rgba[i + 1]);
      raw.addByte(image.rgba[i + 2]);
    }
  }
  final compressed = zlib.encode(raw.takeBytes());
  final png = BytesBuilder(copy: false);
  png.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  final ihdr = ByteData(13)
    ..setUint32(0, image.width)
    ..setUint32(4, image.height)
    ..setUint8(8, 8)
    ..setUint8(9, 2)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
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
