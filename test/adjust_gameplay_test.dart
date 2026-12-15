import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_adjust_gameplay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uses the configured game event tokens and snapshots', () async {
    const channel = MethodChannel('com.adjust.sdk/api');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final analytics = PSAdjustGameplay();
    analytics.reportCorrectAnswer(3);
    analytics.reportStayTime('2026-12-15', 120);
    expect(calls, isEmpty);
    analytics.sdkReady();
    analytics.setStayTime(0);
    final events = calls.where((call) => call.method == 'trackEvent').toList();
    expect(events.map((call) => call.arguments['eventToken']), [
      '57jq4u',
      'wh6go8',
    ]);
    expect(jsonDecode(events[0].arguments['callbackParameters'] as String), {
      'answer_true_c': '3',
    });
    expect(jsonDecode(events[1].arguments['callbackParameters'] as String), {
      'stay_time': '120',
      'stay_date': '2026-12-15',
    });
    expect(
      calls
          .where((call) => call.method == 'addGlobalCallbackParameter')
          .map((call) => call.arguments),
      [
        {'key': 'stay_time', 'value': '120'},
        {'key': 'stay_time', 'value': '0'},
      ],
    );
  });
}
