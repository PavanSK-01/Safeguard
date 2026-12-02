import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/main.dart';

void main() {
  void usePhoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532); // ~ iPhone 13
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
  }

  // The app runs bounded platform checks (location services, permissions,
  // notification state) that never resolve in a unit-test environment. Pumping
  // past those bounds populates the readiness indicator and leaves no timer
  // pending when the tree is disposed.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const RiderGuardApp());
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  }

  testWidgets('home screen offers exactly one monitoring action', (tester) async {
    usePhoneSurface(tester);
    await pumpApp(tester);

    // Header identity.
    expect(find.text('Rider Guard'), findsOneWidget);
    expect(find.text('Krefeld'), findsOneWidget);

    // Monitoring card in the off state with a single primary action.
    expect(find.text('Monitoring is off'), findsOneWidget);
    expect(find.text('START MONITORING'), findsOneWidget);
    expect(find.text('STOP MONITORING'), findsNothing);

    // Compact readiness section is present.
    expect(find.text('System readiness'), findsOneWidget);
  });

  testWidgets('cycling hours show today first and the week on demand',
      (tester) async {
    usePhoneSurface(tester);
    await pumpApp(tester);

    await tester.scrollUntilVisible(
      find.text('Cycling hours'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    // Today's answer is visible without expanding.
    expect(find.text('Cycling hours'), findsOneWidget);
    expect(find.text("Today's cycling hours"), findsOneWidget);
    expect(find.textContaining('Cycling permitted from'), findsOneWidget);
    // The full week is hidden until requested.
    expect(find.text('Thursday'), findsNothing);

    await tester.tap(find.text('Show full week'));
    await tester.pumpAndSettle();

    expect(find.text('Mon, Tue, Wed, Fri, Sat, Sun'), findsOneWidget);
    expect(find.textContaining('19:00 – 09:00'), findsWidgets);
    expect(find.text('Thursday'), findsOneWidget);
    expect(find.textContaining('21:00 – 09:00'), findsWidgets);
    expect(find.textContaining('traffic signs'), findsWidgets);
  });

  testWidgets('settings sheet exposes alerts and independent stages',
      (tester) async {
    usePhoneSurface(tester);
    await pumpApp(tester);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Alerts and preferences'), findsOneWidget);
    expect(find.text('Vibration alerts'), findsOneWidget);
    expect(find.text('System notification banners'), findsOneWidget);
    expect(find.text('Spoken warnings'), findsOneWidget);
    expect(find.text('Warning stages'), findsOneWidget);
    expect(find.textContaining('500 m'), findsWidgets);
    expect(find.textContaining('200 m'), findsWidgets);
    expect(find.textContaining('50 m'), findsWidgets);
  });
}
