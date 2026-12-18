import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_user_properties.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'passes case-sensitive property names and null clears to Android',
    () async {
      const channel = MethodChannel(
        'com.piggywallet.spinfun.pro/user_properties',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });

      await PSUserProperties.set({});
      await PSUserProperties.set({
        'topon_SegmentId': '0',
        'topon_ABTestId_int': '48',
        'topon_ABTestId_rv': null,
      });

      expect(calls, hasLength(1));
      expect(calls.single.method, 'setUserProperties');
      expect(calls.single.arguments, {
        'topon_SegmentId': '0',
        'topon_ABTestId_int': '48',
        'topon_ABTestId_rv': null,
      });
    },
  );
}
