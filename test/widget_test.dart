import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartrace/app/app.dart';
import 'package:heartrace/features/favorites/favorites_providers.dart';
import 'package:heartrace/features/library/library_providers.dart';

void main() {
  testWidgets('底部三个标签可以切换', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaListProvider.overrideWith((ref) => Stream.value([])),
          favoritesListProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: const HearTraceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有音频，点右下角「导入」添加'), findsOneWidget);

    await tester.tap(find.text('收藏').last);
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏的难句'), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('偏好设置'), findsOneWidget);
  });
}
