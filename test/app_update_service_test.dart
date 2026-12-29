import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/update/app_update_service.dart';

Map<String, Object?> _releaseJson({
  String tagName = 'v1.0.3',
  String body = '修复若干问题',
  String htmlUrl = 'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.3',
  List<Map<String, String>> assets = const [
    {
      'name': 'HearTrace-v1.0.3.apk',
      'browser_download_url': 'https://github.com/Berlinjon/heartrace/releases/download/v1.0.3/HearTrace-v1.0.3.apk',
    },
  ],
}) {
  return {
    'tag_name': tagName,
    'body': body,
    'html_url': htmlUrl,
    'assets': assets,
  };
}

void main() {
  group('语义化版本比较', () {
    test('支持去除 v/V 前缀并比较 major.minor.patch', () {
      expect(normalizeReleaseVersion('v1.0.2'), '1.0.2');
      expect(normalizeReleaseVersion('V1.0.2'), '1.0.2');
      expect(compareSemanticVersions('1.0.2', '1.0.1'), greaterThan(0));
      expect(compareSemanticVersions('v1.0.2', '1.0.2'), 0);
      expect(compareSemanticVersions('1.0.1', 'V1.0.2'), lessThan(0));
    });

    test('多位版本号按数值比较而不是字符串比较', () {
      expect(compareSemanticVersions('1.10.0', '1.9.0'), greaterThan(0));
      expect(compareSemanticVersions('2.0.0', '1.99.99'), greaterThan(0));
      expect(compareSemanticVersions('1.0', '1.0.0'), 0);
      expect(compareSemanticVersions('1.0.0', '1.0.0.0'), 0);
    });

    test('无法解析的版本号返回 null', () {
      expect(parseSemanticVersion(''), isNull);
      expect(parseSemanticVersion('latest'), isNull);
      expect(compareSemanticVersions('1.0.2', 'abc'), isNull);
    });
  });

  group('GitHub Release JSON 解析', () {
    test('优先选择 .apk 资源的 browser_download_url', () {
      final parsed = parseGithubLatestRelease(
        jsonEncode(
          _releaseJson(
            assets: const [
              {
                'name': 'notes.txt',
                'browser_download_url': 'https://github.com/Berlinjon/heartrace/releases/download/v1.0.3/notes.txt',
              },
              {
                'name': 'HearTrace-v1.0.3.apk',
                'browser_download_url': 'https://github.com/Berlinjon/heartrace/releases/download/v1.0.3/HearTrace-v1.0.3.apk',
              },
            ],
          ),
        ),
      );

      expect(parsed, isNotNull);
      expect(parsed!.version, '1.0.3');
      expect(parsed.releaseNotes, '修复若干问题');
      expect(
        parsed.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/download/v1.0.3/HearTrace-v1.0.3.apk',
      );
      expect(
        parsed.releasePageUrl,
        'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.3',
      );
    });

    test('没有 .apk 时回退到 html_url', () {
      final parsed = parseGithubLatestRelease(
        jsonEncode(
          _releaseJson(
            assets: const [
              {
                'name': 'HearTrace-v1.0.3.aab',
                'browser_download_url': 'https://github.com/Berlinjon/heartrace/releases/download/v1.0.3/HearTrace-v1.0.3.aab',
              },
            ],
          ),
        ),
      );

      expect(parsed, isNotNull);
      expect(
        parsed!.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.3',
      );
    });

    test('缺少 tag_name 或 JSON 非法时返回 null', () {
      expect(parseGithubLatestRelease('{"body":"x"}'), isNull);
      expect(parseGithubLatestRelease('not-json'), isNull);
    });
  });

  group('AppUpdateService 检查结果', () {
    test('远端版本更高时返回 updateAvailable，并带上 APK 直链', () async {
      late Uri requestedUri;
      late Map<String, String> requestedHeaders;
      final service = AppUpdateService(
        currentVersion: '1.0.2',
        fetcher: (uri, {required headers, required timeout}) async {
          requestedUri = uri;
          requestedHeaders = headers;
          expect(timeout, kAppUpdateTimeout);
          return AppUpdateHttpResponse(
            statusCode: 200,
            body: jsonEncode(_releaseJson()),
          );
        },
      );

      final result = await service.checkForUpdate();
      expect(requestedUri.toString(), kGithubLatestReleaseApiUrl);
      expect(requestedHeaders['Accept'], 'application/vnd.github+json');
      expect(requestedHeaders['User-Agent'], 'HearTrace/1.0.2');
      expect(result, isA<AppUpdateAvailable>());
      final available = result as AppUpdateAvailable;
      expect(available.latestVersion, '1.0.3');
      expect(available.releaseNotes, '修复若干问题');
      expect(available.downloadUrl, contains('.apk'));
    });

    test('远端版本不高于当前版本时返回 upToDate', () async {
      final service = AppUpdateService(
        currentVersion: '1.0.3',
        fetcher: (uri, {required headers, required timeout}) async {
          return AppUpdateHttpResponse(
            statusCode: 200,
            body: jsonEncode(_releaseJson(tagName: 'v1.0.3')),
          );
        },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateUpToDate>());
      expect((result as AppUpdateUpToDate).currentVersion, '1.0.3');
    });

    test('非 200 响应返回带中文提示和发布页链接的 error', () async {
      final service = AppUpdateService(
        currentVersion: kAppVersion,
        fetcher: (uri, {required headers, required timeout}) async {
          return const AppUpdateHttpResponse(
            statusCode: 403,
            body: 'forbidden',
          );
        },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateError>());
      final error = result as AppUpdateError;
      expect(error.message, contains('403'));
      expect(error.message, contains('检查更新失败'));
      expect(error.releasesUrl, kGithubReleasesPageUrl);
    });

    test('网络异常与超时返回友好中文 error', () async {
      final networkService = AppUpdateService(
        fetcher: (uri, {required headers, required timeout}) async {
          throw const SocketException('failed host lookup');
        },
      );
      final networkResult = await networkService.checkForUpdate();
      expect(networkResult, isA<AppUpdateError>());
      expect((networkResult as AppUpdateError).message, contains('网络'));
      expect(networkResult.releasesUrl, kGithubReleasesPageUrl);

      final timeoutService = AppUpdateService(
        timeout: const Duration(milliseconds: 20),
        fetcher: (uri, {required headers, required timeout}) {
          return Completer<AppUpdateHttpResponse>().future;
        },
      );
      final timeoutResult = await timeoutService.checkForUpdate();
      expect(timeoutResult, isA<AppUpdateError>());
      expect((timeoutResult as AppUpdateError).message, contains('超时'));
    });

    test('默认 HttpClient fetcher 可读取本地 HTTP 服务响应', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.headers.value('accept'), 'application/vnd.github+json');
        expect(request.headers.value('user-agent'), 'HearTrace/$kAppVersion');
        request.response.statusCode = 200;
        request.response.write(jsonEncode(_releaseJson(tagName: 'v9.9.9')));
        await request.response.close();
      });

      final service = AppUpdateService(
        latestReleaseUri: Uri.parse(
          'http://${server.address.address}:${server.port}/latest',
        ),
      );
      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateAvailable>());
      expect((result as AppUpdateAvailable).latestVersion, '9.9.9');
    });
  });
}
