import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s2200/main.dart';
import 'package:s2200/modules/common/utils/juntek_tool.dart';
import 'package:s2200/pages/Widget/amp_gauge.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  testWidgets('dash shows settings when nothing is connected', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const S2200App());
    await tester.pump();
    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(find.textContaining('Connect pack'), findsOneWidget);
  });

  test('juntek names and vat frames', () {
    expect(likelyJuntekName('VAT-1230'), isTrue);
    expect(likelyJuntekName('KG140F'), isTrue);
    expect(likelyJuntekName('BTG004'), isTrue);
    expect(likelyJuntekName('lily fridge'), isFalse);
    final map = parseJuntekFrame(
      Uint8List.fromList([0xbb, 0x12, 0x02, 0xc0, 0x84, 0x14, 0xd8, 0x67, 0xee]),
    );
    expect(map[0xc0], 1202);
    expect(map[0xd8], 8414);
    final ascii = parseJuntekAscii(':r50=1,123,1198,1090,7421,');
    expect(ascii?.volts, 11.98);
    expect(ascii?.amps, 10.90);
    expect(ascii?.ahRemain, 7.421);
    expect(parseJuntekR51Cap(':r51=1,211,3000,100,2000,2000,10000,151,10,7,200,120,90,'), 20.0);
    expect(parseJuntekR51Cap(':r51=1,211,3000,100,2000,2000,10000,151,10,7,1000,120,90,'), 100.0);
    expect(parseJuntekFrame(Uint8List.fromList([0xbb, 0x10, 0x00, 0xb0, 0xee]))[0xb0], 1000);
    expect(JuntekLive(ahRemain: 97.5, capacityAh: 150).soc, closeTo(65, 0.1));
    expect(JuntekLive(ahRemain: 97.5, capacityAh: 100).soc, closeTo(97.5, 0.1));
    expect(parseJuntekAscii(':r50=1,123,1198,1090,7421,2749,437,298,113,0,0,1,69,')?.charging, isTrue);
    expect(parseJuntekAscii(':r50=1,123,1198,1090,7421,2749,437,298,113,0,0,0,69,')?.charging, isFalse);
  });

  test('juntek r50 temperature parsing', () {
    final live1 = parseJuntekAscii(':r50=1,123,1198,1090,7421,2749,437,298,113,0,0,1,69,');
    expect(live1?.tempC, 13);

    final live2 = parseJuntekAscii(':r50=2,215,2056,200,5408,4592,9437,14353,134,4112,0,0,162,30682,');
    expect(live2?.tempC, 34);

    final live3 = parseJuntekAscii(':r50=1,220,5366,5410,416983,289634,1427701,88851,128,0,0,1,3,4277,');
    expect(live3?.tempC, 28);

    final liveNegative = parseJuntekAscii(':r50=1,100,1200,100,5000,1000,1000,1000,80,0,0,0,10,');
    expect(liveNegative?.tempC, -20);

    final liveNoTemp = parseJuntekAscii(':r50=1,123,1198,1090,7421,');
    expect(liveNoTemp?.tempC, isNull);
  });

  test('JuntekLive copyWith preserves tempC', () {
    final live = JuntekLive(volts: 12.5, tempC: 25);
    final copied = live.copyWith(amps: 5.0);
    expect(copied.volts, 12.5);
    expect(copied.tempC, 25);
    expect(copied.amps, 5.0);

    final overwritten = live.copyWith(tempC: 30);
    expect(overwritten.tempC, 30);
  });

  test('juntek temperature out of range treated as unavailable', () {
    final tooLow = parseJuntekAscii(':r50=1,100,1200,100,5000,1000,1000,1000,50,0,0,0,10,');
    expect(tooLow?.tempC, isNull);

    final tooHigh = parseJuntekAscii(':r50=1,100,1200,100,5000,1000,1000,1000,230,0,0,0,10,');
    expect(tooHigh?.tempC, isNull);

    final edgeLow = parseJuntekAscii(':r50=1,100,1200,100,5000,1000,1000,1000,60,0,0,0,10,');
    expect(edgeLow?.tempC, -40);

    final edgeHigh = parseJuntekAscii(':r50=1,100,1200,100,5000,1000,1000,1000,225,0,0,0,10,');
    expect(edgeHigh?.tempC, 125);
  });

  test('watt meter scale snaps', () {
    expect(wattScaleFor(30), 50);
    expect(wattScaleFor(70), 100);
    expect(wattScaleFor(-150), 200);
    expect(wattScaleFor(350), 500);
    expect(wattScaleFor(700), 1000);
  });
}
