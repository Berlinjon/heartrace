import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../settings/app_settings.dart';

/// GitHub 最新 Release API。
const String kGithubLatestReleaseApiUrl =
    'https://api.github.com/repos/Berlinjon/heartrace/releases/latest';

/// 检查失败时的兜底发布页。
const String kGithubReleasesPageUrl =
    'https://github.com/Berlinjon/heartrace/releases';

/// 更新检查请求超时。
const Duration kAppUpdateTimeout = Duration(seconds: 10);

/// 可注入的 HTTP 拉取函数，便于单元测试替换真实网络。
typedef AppUpdateFetcher = Future<AppUpdateHttpResponse> Function(
  Uri uri, {
  required Map<String, String> headers,
  required Duration timeout,
});

/// 一次 HTTP 响应的精简结果。
class AppUpdateHttpResponse {
  const AppUpdateHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// GitHub Release 解析结果。
class GithubReleaseInfo {
  const GithubReleaseInfo({
    required this.version,
    required this.releaseNotes,
    required this.releasePageUrl,
    required this.downloadUrl,
  });

  final String version;
  final String releaseNotes;
  final String releasePageUrl;
  final String downloadUrl;
}

/// 应用内检查更新的结构化结果。
sealed class AppUpdateCheckResult {
  const AppUpdateCheckResult();
}

/// 当前已是最新版本。
final class AppUpdateUpToDate extends AppUpdateCheckResult {
  const AppUpdateUpToDate({required this.currentVersion});

  final String currentVersion;
}

/// 发现可用新版本。
final class AppUpdateAvailable extends AppUpdateCheckResult {
  const AppUpdateAvailable({
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
  });

  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String releasePageUrl;
}

/// 检查失败（网络、超时、非 200、解析失败等）。
final class AppUpdateError extends AppUpdateCheckResult {
  const AppUpdateError({
    required this.message,
    this.releasesUrl = kGithubReleasesPageUrl,
  });

  final String message;
  final String releasesUrl;
}

/// 去除版本号前导 `v` / `V` 与首尾空白。
String normalizeReleaseVersion(String raw) {
  var value = raw.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1).trim();
  }
  return value;
}

/// 解析 `major.minor.patch` 语义化版本；缺段按 0 处理。无法解析时返回 null。
List<int>? parseSemanticVersion(String raw) {
  final normalized = normalizeReleaseVersion(raw);
  if (normalized.isEmpty) return null;

  final core = normalized.split(RegExp('[-+]')).first;
  if (core.isEmpty) return null;

  final parts = core.split('.');
  if (parts.isEmpty) return null;

  final numbers = <int>[];
  for (final part in parts) {
    if (part.isEmpty) return null;
    final value = int.tryParse(part);
    if (value == null || value < 0) return null;
    numbers.add(value);
  }
  return numbers;
}

/// 比较两个语义化版本。`a > b` 返回正数，相等返回 0，`a < b` 返回负数。
/// 任一侧无法解析时返回 null。
int? compareSemanticVersions(String a, String b) {
  final left = parseSemanticVersion(a);
  final right = parseSemanticVersion(b);
  if (left == null || right == null) return null;

  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final lv = i < left.length ? left[i] : 0;
    final rv = i < right.length ? right[i] : 0;
    if (lv != rv) return lv.compareTo(rv);
  }
  return 0;
}

/// 从 GitHub latest release JSON 中解析版本、说明与下载链接。
GithubReleaseInfo? parseGithubLatestRelease(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;

    final tagName = decoded['tag_name']?.toString() ?? '';
    final version = normalizeReleaseVersion(tagName);
    if (version.isEmpty || parseSemanticVersion(version) == null) {
      return null;
    }

    final releasePageUrl =
        _nonEmptyString(decoded['html_url']) ?? kGithubReleasesPageUrl;
    final releaseNotes = decoded['body']?.toString().trim() ?? '';
    final apkUrl = _findApkDownloadUrl(decoded['assets']);

    return GithubReleaseInfo(
      version: version,
      releaseNotes: releaseNotes,
      releasePageUrl: releasePageUrl,
      downloadUrl: apkUrl ?? releasePageUrl,
    );
  } catch (_) {
    return null;
  }
}

String? _findApkDownloadUrl(Object? assets) {
  if (assets is! List) return null;
  for (final asset in assets) {
    if (asset is! Map) continue;
    final name = asset['name']?.toString() ?? '';
    final url = _nonEmptyString(asset['browser_download_url']);
    if (name.toLowerCase().endsWith('.apk') && url != null) {
      return url;
    }
  }
  return null;
}

String? _nonEmptyString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// 构造 GitHub Releases API 请求头。
Map<String, String> buildGithubReleaseHeaders([String version = kAppVersion]) {
  return {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'HearTrace/$version',
  };
}

/// 使用 `dart:io` [HttpClient] 拉取最新 Release。
Future<AppUpdateHttpResponse> defaultAppUpdateFetcher(
  Uri uri, {
  required Map<String, String> headers,
  required Duration timeout,
}) async {
  final client = HttpClient();
  client.connectionTimeout = timeout;
  client.userAgent = headers['User-Agent'];
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    return AppUpdateHttpResponse(statusCode: response.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}

/// 应用内更新检测服务：请求 GitHub 最新 Release 并与当前版本比较。
class AppUpdateService {
  AppUpdateService({
    AppUpdateFetcher? fetcher,
    this.currentVersion = kAppVersion,
    this.timeout = kAppUpdateTimeout,
    Uri? latestReleaseUri,
  }) : fetcher = fetcher ?? defaultAppUpdateFetcher,
       latestReleaseUri =
           latestReleaseUri ?? Uri.parse(kGithubLatestReleaseApiUrl);

  final AppUpdateFetcher fetcher;
  final String currentVersion;
  final Duration timeout;
  final Uri latestReleaseUri;

  /// 检查是否有新版本，始终返回结构化结果，不向外抛出网络异常。
  Future<AppUpdateCheckResult> checkForUpdate() async {
    late final AppUpdateHttpResponse response;
    try {
      response = await fetcher(
        latestReleaseUri,
        headers: buildGithubReleaseHeaders(currentVersion),
        timeout: timeout,
      ).timeout(timeout);
    } on TimeoutException {
      return const AppUpdateError(message: '检查更新超时，请稍后重试，或打开发布页查看最新版本。');
    } on SocketException {
      return const AppUpdateError(message: '无法连接更新服务器，请检查网络后重试，或打开发布页查看最新版本。');
    } on HandshakeException {
      return const AppUpdateError(message: '无法安全连接更新服务器，请稍后重试，或打开发布页查看最新版本。');
    } on HttpException {
      return const AppUpdateError(message: '检查更新失败，请稍后重试，或打开发布页查看最新版本。');
    } catch (_) {
      return const AppUpdateError(message: '检查更新失败，请检查网络后重试，或打开发布页查看最新版本。');
    }

    if (response.statusCode != 200) {
      return AppUpdateError(
        message: '检查更新失败（服务器返回 ${response.statusCode}），请稍后重试，或打开发布页查看最新版本。',
      );
    }

    final release = parseGithubLatestRelease(response.body);
    if (release == null) {
      return const AppUpdateError(message: '无法解析最新版本信息，请打开发布页查看。');
    }

    final comparison = compareSemanticVersions(release.version, currentVersion);
    if (comparison == null) {
      return const AppUpdateError(message: '无法比较版本号，请打开发布页查看最新版本。');
    }

    if (comparison > 0) {
      return AppUpdateAvailable(
        latestVersion: release.version,
        releaseNotes: release.releaseNotes,
        downloadUrl: release.downloadUrl,
        releasePageUrl: release.releasePageUrl,
      );
    }

    return AppUpdateUpToDate(currentVersion: currentVersion);
  }
}
