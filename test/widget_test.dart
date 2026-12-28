import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tingjian/app/app.dart';

void main() {
  testWidgets('底部三个标签可以切换', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: TingjianApp()));
    await tester.pumpAndSettle();

    expect(find.text('还没有音频，导入功能将在下一阶段推出'), findsOneWidget);

    await tester.tap(find.text('收藏').last);
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏的生词和难句'), findsOneWidget);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('听见 · 英语精听'), findsOneWidget);
  });
}
