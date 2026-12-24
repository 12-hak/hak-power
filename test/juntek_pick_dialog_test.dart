import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s2200/main.dart';
import 'package:s2200/modules/common/utils/juntek_tool.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openJuntekPicker(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const S2200App());
  await tester.pump();
  await tester.tap(find.byIcon(Icons.settings));
  await tester.pumpAndSettle();
  expect(find.text('Connect Juntek'), findsOneWidget);
  await tester.tap(find.text('Connect Juntek'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  expect(find.text('Connect Juntek VA'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hak/sound'),
      (call) async {
        if (call.method == 'fridgeMuted') return false;
        return null;
      },
    );
  });

  testWidgets('repeated live updates while the picker closes do not pop Settings or the dash', (tester) async {
    await _openJuntekPicker(tester);
    JuntekTool.instance.debugEmitHits([
      JuntekHit(id: 'AA:BB:CC:DD:EE:01', name: 'Juntek', rssi: -50, likely: true),
    ]);
    await tester.pump();
    expect(find.widgetWithText(ListTile, 'Juntek'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Juntek'));
    await tester.pump();

    // Meter reports live, then keeps streaming readings while the dialog animates closed.
    for (var i = 0; i < 4; i++) {
      JuntekTool.instance.debugEmitLive(JuntekLive(status: 'live', volts: 13.2, ahRemain: 90));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();

    expect(find.text('Connect Juntek VA'), findsNothing);
    // Settings (or at least the dash) must still be on screen: never an empty navigator.
    expect(find.text('Settings'), findsOneWidget, reason: 'extra pops removed the Settings page');
    expect(find.byType(Navigator), findsOneWidget);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    expect(nav.canPop(), isTrue, reason: 'Settings should still be above the dash');
  });

  testWidgets('live updates arriving after the picker has closed leave Settings alone', (tester) async {
    await _openJuntekPicker(tester);
    JuntekTool.instance.debugEmitLive(JuntekLive(status: 'live', volts: 13.2));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      JuntekTool.instance.debugEmitLive(JuntekLive(status: 'live', volts: 13.1));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('Cancel still closes only the picker', (tester) async {
    await _openJuntekPicker(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Juntek VA'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a single live update closes only the picker', (tester) async {
    await _openJuntekPicker(tester);
    JuntekTool.instance.debugEmitLive(JuntekLive(status: 'live', volts: 13.2));
    await tester.pumpAndSettle();
    expect(find.text('Connect Juntek VA'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });
}
