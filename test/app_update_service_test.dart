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

  group('GitHub 网页版 latest 重定向解析', () {
    final requestUri = Uri.parse(kGithubLatestReleasePageUrl);

    test('从绝对 Location 提取 tag 并构造 APK 直链', () {
      final parsed = parseGithubLatestReleaseRedirect(
        statusCode: 302,
        location: 'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.4',
        requestUri: requestUri,
      );

      expect(parsed, isNotNull);
      expect(parsed!.version, '1.0.4');
      expect(parsed.releaseNotes, kAppUpdateFallbackReleaseNotes);
      expect(
        parsed.releasePageUrl,
        'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.4',
      );
      expect(
        parsed.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/download/v1.0.4/HearTrace-v1.0.4.apk',
      );
    });

    test('支持相对路径 Location', () {
      expect(
        extractReleaseTagFromLocation(
          '/Berlinjon/heartrace/releases/tag/v1.0.4',
          requestUri: requestUri,
        ),
        'v1.0.4',
      );
    });

    test('非重定向状态或无法解析 tag 时返回 null', () {
      expect(
        parseGithubLatestReleaseRedirect(
          statusCode: 200,
          location:
              'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.4',
          requestUri: requestUri,
        ),
        isNull,
      );
      expect(
        parseGithubLatestReleaseRedirect(
          statusCode: 302,
          location: 'https://github.com/Berlinjon/heartrace/releases',
          requestUri: requestUri,
        ),
        isNull,
      );
    });
  });

  group('AppUpdateService 检查结果', () {
    test('远端版本更高时返回 updateAvailable，并带上 APK 直链', () async {
      late Uri requestedUri;
      late Map<String, String> requestedHeaders;
      final service = AppUpdateService(
        currentVersion: '1.0.2',
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              requestedUri = uri;
              requestedHeaders = headers;
              expect(timeout, kAppUpdateTimeout);
              expect(followRedirects, isTrue);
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
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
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

    test('非 200 且非限流响应返回带中文提示和发布页链接的 error', () async {
      final service = AppUpdateService(
        currentVersion: kAppVersion,
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              expect(uri.toString(), kGithubLatestReleaseApiUrl);
              return const AppUpdateHttpResponse(
                statusCode: 500,
                body: 'error',
              );
            },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateError>());
      final error = result as AppUpdateError;
      expect(error.message, contains('500'));
      expect(error.message, contains('检查更新失败'));
      expect(error.releasesUrl, kGithubReleasesPageUrl);
    });

    test('网络异常与超时返回友好中文 error', () async {
      final networkService = AppUpdateService(
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              throw const SocketException('failed host lookup');
            },
      );
      final networkResult = await networkService.checkForUpdate();
      expect(networkResult, isA<AppUpdateError>());
      expect((networkResult as AppUpdateError).message, contains('网络'));
      expect(networkResult.releasesUrl, kGithubReleasesPageUrl);

      final timeoutService = AppUpdateService(
        timeout: const Duration(milliseconds: 20),
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) {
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

    test('API 返回 403 时降级解析 302 Location 并发现新版本', () async {
      final requested = <Uri>[];
      final followFlags = <bool>[];
      final service = AppUpdateService(
        currentVersion: '1.0.3',
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              requested.add(uri);
              followFlags.add(followRedirects);
              expect(timeout, kAppUpdateTimeout);
              if (uri.toString() == kGithubLatestReleaseApiUrl) {
                expect(headers['Accept'], 'application/vnd.github+json');
                return const AppUpdateHttpResponse(
                  statusCode: 403,
                  body: 'rate limited',
                );
              }
              expect(uri.toString(), kGithubLatestReleasePageUrl);
              expect(followRedirects, isFalse);
              expect(headers['User-Agent'], 'HearTrace/1.0.3');
              return const AppUpdateHttpResponse(
                statusCode: 302,
                body: '',
                headers: {
                  'Location': 'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.4',
                },
              );
            },
      );

      final result = await service.checkForUpdate();
      expect(requested.map((uri) => uri.toString()), [
        kGithubLatestReleaseApiUrl,
        kGithubLatestReleasePageUrl,
      ]);
      expect(followFlags, [true, false]);
      expect(result, isA<AppUpdateAvailable>());
      final available = result as AppUpdateAvailable;
      expect(available.latestVersion, '1.0.4');
      expect(available.releaseNotes, kAppUpdateFallbackReleaseNotes);
      expect(
        available.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/download/v1.0.4/HearTrace-v1.0.4.apk',
      );
      expect(
        available.releasePageUrl,
        'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.4',
      );
    });

    test('API 返回 429 时降级解析 302 Location，已是最新则返回 upToDate', () async {
      final service = AppUpdateService(
        currentVersion: '1.0.3',
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              if (uri.toString() == kGithubLatestReleaseApiUrl) {
                return const AppUpdateHttpResponse(
                  statusCode: 429,
                  body: 'too many requests',
                );
              }
              expect(uri.toString(), kGithubLatestReleasePageUrl);
              expect(followRedirects, isFalse);
              return const AppUpdateHttpResponse(
                statusCode: 302,
                body: '',
                headers: {
                  'location': 'https://github.com/Berlinjon/heartrace/releases/tag/v1.0.3',
                },
              );
            },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateUpToDate>());
      expect((result as AppUpdateUpToDate).currentVersion, '1.0.3');
    });

    test('API 限流后可解析相对路径 Location', () async {
      final service = AppUpdateService(
        currentVersion: '1.0.3',
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              if (uri.toString() == kGithubLatestReleaseApiUrl) {
                return const AppUpdateHttpResponse(
                  statusCode: 403,
                  body: 'forbidden',
                );
              }
              return const AppUpdateHttpResponse(
                statusCode: 302,
                body: '',
                headers: {
                  'Location': '/Berlinjon/heartrace/releases/tag/v1.0.5',
                },
              );
            },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateAvailable>());
      final available = result as AppUpdateAvailable;
      expect(available.latestVersion, '1.0.5');
      expect(
        available.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/download/v1.0.5/HearTrace-v1.0.5.apk',
      );
    });

    test('API 限流且网页降级也失败时返回友好中文 error', () async {
      final service = AppUpdateService(
        currentVersion: kAppVersion,
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              if (uri.toString() == kGithubLatestReleaseApiUrl) {
                return const AppUpdateHttpResponse(
                  statusCode: 403,
                  body: 'forbidden',
                );
              }
              return const AppUpdateHttpResponse(
                statusCode: 500,
                body: 'error',
              );
            },
      );

      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateError>());
      final error = result as AppUpdateError;
      expect(error.message, contains('检查更新失败'));
      expect(error.message, isNot(contains('403')));
      expect(error.message, isNot(contains('500')));
      expect(error.releasesUrl, kGithubReleasesPageUrl);
    });

    test('默认 HttpClient fetcher 在 API 403 后读取网页 302 Location', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/api/latest') {
          request.response.statusCode = 403;
          request.response.write('rate limited');
          await request.response.close();
          return;
        }
        if (request.uri.path == '/releases/latest') {
          expect(request.headers.value('accept'), 'text/html');
          request.response.statusCode = 302;
          request.response.headers.set(
            'Location',
            '/Berlinjon/heartrace/releases/tag/v9.9.9',
          );
          await request.response.close();
          return;
        }
        fail('不应跟随重定向到 ${request.uri}');
      });

      final origin = 'http://${server.address.address}:${server.port}';
      final service = AppUpdateService(
        currentVersion: '1.0.3',
        latestReleaseUri: Uri.parse('$origin/api/latest'),
        latestReleasePageUri: Uri.parse('$origin/releases/latest'),
      );
      final result = await service.checkForUpdate();
      expect(result, isA<AppUpdateAvailable>());
      final available = result as AppUpdateAvailable;
      expect(available.latestVersion, '9.9.9');
      expect(
        available.downloadUrl,
        'https://github.com/Berlinjon/heartrace/releases/download/v9.9.9/HearTrace-v9.9.9.apk',
      );
    });
  });
}
