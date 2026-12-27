import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s2200/modules/common/utils/juntek_tool.dart';
import 'package:s2200/pages/Widget/juntek_face.dart';

void main() {
  testWidgets('JuntekFace shows temperature when available', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JuntekFace(
            live: JuntekLive(
              status: 'live',
              volts: 13.2,
              amps: 5.5,
              watts: 72.6,
              ahRemain: 90.0,
              capacityAh: 100.0,
              tempC: 34,
            ),
          ),
        ),
      ),
    );

    expect(find.text('34'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
  });

  testWidgets('JuntekFace shows dash when temperature unavailable', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JuntekFace(
            live: JuntekLive(
              status: 'live',
              volts: 13.2,
              amps: 5.5,
              watts: 72.6,
              ahRemain: 90.0,
              capacityAh: 100.0,
            ),
          ),
        ),
      ),
    );

    final dashFinder = find.text('—');
    expect(dashFinder, findsWidgets);
  });

  testWidgets('JuntekFace shows negative temperature', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JuntekFace(
            live: JuntekLive(
              status: 'live',
              volts: 13.2,
              amps: 5.5,
              watts: 72.6,
              tempC: -15,
            ),
          ),
        ),
      ),
    );

    expect(find.text('-15'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
  });

  testWidgets('JuntekFace shows idle state without crashing', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JuntekFace(
            live: JuntekLive(status: 'idle'),
          ),
        ),
      ),
    );

    expect(find.text('IDLE'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
  });
}
