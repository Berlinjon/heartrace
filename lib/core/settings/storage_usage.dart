import 'dart:io';

import 'package:path/path.dart' as p;

/// 本地已导入音频存储占用统计结果。
class StorageUsageSummary {
  const StorageUsageSummary({
    required this.totalBytes,
    required this.fileCount,
  });

  static const empty = StorageUsageSummary(totalBytes: 0, fileCount: 0);

  final int totalBytes;
  final int fileCount;

  @override
  bool operator ==(Object other) =>
      other is StorageUsageSummary &&
      other.totalBytes == totalBytes &&
      other.fileCount == fileCount;

  @override
  int get hashCode => Object.hash(totalBytes, fileCount);
}

/// 统计 `<docsDir>/media` 目录下已导入音频占用的磁盘空间与文件数量。
Future<StorageUsageSummary> calculateMediaStorageUsage(
  Directory docsDir,
) async {
  final mediaDir = Directory(p.join(docsDir.path, 'media'));
  if (!await mediaDir.exists()) {
    return StorageUsageSummary.empty;
  }

  var totalBytes = 0;
  var fileCount = 0;
  try {
    await for (final entity in mediaDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        try {
          totalBytes += await entity.length();
          fileCount++;
        } catch (_) {
          // 跳过读取异常的单个文件，保证统计不崩溃。
        }
      }
    }
  } catch (_) {
    // 目录遍历异常时返回已统计结果。
  }

  return StorageUsageSummary(totalBytes: totalBytes, fileCount: fileCount);
}

/// 将字节数格式化为易读的体积文本（B / KB / MB / GB）。
String formatStorageSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const kb = 1024;
  const mb = 1024 * 1024;
  const gb = 1024 * 1024 * 1024;
  if (bytes < mb) return '${(bytes / kb).toStringAsFixed(1)} KB';
  if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / gb).toStringAsFixed(2)} GB';
}
