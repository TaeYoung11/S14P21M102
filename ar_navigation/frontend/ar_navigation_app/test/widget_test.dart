import 'package:flutter_test/flutter_test.dart';

import 'package:ar_navigation_app/main.dart';

void main() {
  testWidgets('Permission screen is shown when not approved', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp(isPermissionApproved: false));

    expect(find.text('권한 안내'), findsOneWidget);
    expect(find.text('확인 및 시작'), findsOneWidget);
  });
}
