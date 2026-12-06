import 'package:flutter_test/flutter_test.dart';
import 'package:geo_tag_camera/app/app.dart';

void main() {
  testWidgets('App boots on splash and navigates to login',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MunicipalApp(cameras: []));
    expect(find.byType(MunicipalApp), findsOneWidget);

    // Splash waits 2s (session restore is capped at 3s); advance past it
    // and let the route transition finish so no timers are left pending.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Citizen Login'), findsOneWidget);
  });
}
