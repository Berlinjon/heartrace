import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:heartrace/core/settings/app_settings.dart';
import 'package:heartrace/core/settings/storage_usage.dart';
import 'package:heartrace/core/update/app_update_service.dart';
import 'package:heartrace/features/settings/settings_page.dart';
import 'package:heartrace/features/settings/settings_providers.dart';

Future<void> _pumpSettings(
  WidgetTester tester, {
  required AppUpdateService service,
  required List<Uri> launched,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appSettingsStorageProvider.overrideWithValue(
          InMemoryAppSettingsStorage(),
        ),
        mediaStorageUsageProvider.overrideWith(
          (ref) async => StorageUsageSummary.empty,
        ),
        appUpdateServiceProvider.overrideWithValue(service),
        externalUrlLauncherProvider.overrideWithValue((uri) async {
          launched.add(uri);
          return true;
        }),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -500));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('设置页展示检查更新入口与当前版本号', (tester) async {
    await _pumpSettings(
      tester,
      service: AppUpdateService(
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              return AppUpdateHttpResponse(
                statusCode: 200,
                body: jsonEncode({'tag_name': 'v$kAppVersion', 'assets': []}),
              );
            },
      ),
      launched: <Uri>[],
    );

    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('当前版本 v$kAppVersion'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsWidgets);
  });

  testWidgets('检查更新：已是最新时提示当前版本', (tester) async {
    await _pumpSettings(
      tester,
      service: AppUpdateService(
        currentVersion: kAppVersion,
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              return AppUpdateHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'tag_name': 'v$kAppVersion',
                  'html_url': kGithubReleasesPageUrl,
                  'assets': [],
                }),
              );
            },
      ),
      launched: <Uri>[],
    );

    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();

    expect(find.text('当前已是最新版本（v$kAppVersion）'), findsOneWidget);
  });

  testWidgets('检查更新：发现新版本后可稍后再说或下载', (tester) async {
    final launched = <Uri>[];
    const apkUrl =
        'https://github.com/Berlinjon/heartrace/releases/download/v1.3.1/HearTrace-v1.3.1.apk';

    await _pumpSettings(
      tester,
      service: AppUpdateService(
        currentVersion: kAppVersion,
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              return AppUpdateHttpResponse(
                statusCode: 200,
                body: jsonEncode({
                  'tag_name': 'v1.3.1',
                  'body': '新增应用内检查更新',
                  'html_url': 'https://github.com/Berlinjon/heartrace/releases/tag/v1.3.1',
                  'assets': [
                    {
                      'name': 'HearTrace-v1.3.1.apk',
                      'browser_download_url': apkUrl,
                    },
                  ],
                }),
              );
            },
      ),
      launched: launched,
    );

    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('最新版本：v1.3.1'), findsOneWidget);
    expect(find.text('新增应用内检查更新'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings_check_update_later')));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsNothing);
    expect(launched, isEmpty);

    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings_check_update_download')),
    );
    await tester.pumpAndSettle();

    expect(launched, [Uri.parse(apkUrl)]);
  });

  testWidgets('检查更新：失败时可打开发布页，且检查中不可重复点击', (tester) async {
    final launched = <Uri>[];
    final gate = Completer<void>();
    var calls = 0;

    await _pumpSettings(
      tester,
      service: AppUpdateService(
        fetcher:
            (
              uri, {
              required headers,
              required timeout,
              followRedirects = true,
            }) async {
              calls += 1;
              await gate.future;
              return const AppUpdateHttpResponse(
                statusCode: 500,
                body: 'error',
              );
            },
      ),
      launched: launched,
    );

    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings_check_update')));
    await tester.pump();
    expect(calls, 1);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('检查更新失败'), findsOneWidget);
    expect(find.textContaining('500'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('settings_check_update_open_releases')),
    );
    await tester.pumpAndSettle();
    expect(launched, [Uri.parse(kGithubReleasesPageUrl)]);
  });
}
