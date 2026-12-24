import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s2200/main.dart';
import 'package:s2200/modules/common/utils/fridge_protocol.dart';
import 'package:s2200/modules/common/utils/fridge_tool.dart';
import 'package:s2200/pages/Widget/fridge_pick.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openFridgePicker(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const S2200App());
  await tester.pump();
  await tester.tap(find.byIcon(Icons.settings));
  await tester.pumpAndSettle();
  expect(find.text('Connect fridge'), findsOneWidget);
  await tester.tap(find.text('Connect fridge'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  expect(find.byType(FridgePickDialog), findsOneWidget);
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
    await _openFridgePicker(tester);
    FridgeTool.instance.debugEmitHits([
      FridgeHit(id: 'AA:BB:CC:DD:EE:02', name: 'Brass Monkey', rssi: -50, likely: true),
    ]);
    await tester.pump();
    expect(find.widgetWithText(ListTile, 'Brass Monkey'), findsOneWidget);
    // Don't tap the row: a real connect attempt fails without BLE hardware and
    // arms the fridge reconnect timer. The bug is in the live-stream listener.

    // Fridge reports live, then keeps streaming readings while the dialog animates closed.
    for (var i = 0; i < 4; i++) {
      FridgeTool.instance.debugEmitLive(FridgeLive(status: 'live'));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();

    expect(find.byType(FridgePickDialog), findsNothing);
    // Settings (or at least the dash) must still be on screen: never an empty navigator.
    expect(find.text('Settings'), findsOneWidget, reason: 'extra pops removed the Settings page');
    expect(find.byType(Navigator), findsOneWidget);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    expect(nav.canPop(), isTrue, reason: 'Settings should still be above the dash');
  });

  testWidgets('live updates arriving after the picker has closed leave Settings alone', (tester) async {
    await _openFridgePicker(tester);
    FridgeTool.instance.debugEmitLive(FridgeLive(status: 'live'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      FridgeTool.instance.debugEmitLive(FridgeLive(status: 'live'));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('Cancel still closes only the picker', (tester) async {
    await _openFridgePicker(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(FridgePickDialog), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a single live update closes only the picker', (tester) async {
    await _openFridgePicker(tester);
    FridgeTool.instance.debugEmitLive(FridgeLive(status: 'live'));
    await tester.pumpAndSettle();
    expect(find.byType(FridgePickDialog), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });
}
