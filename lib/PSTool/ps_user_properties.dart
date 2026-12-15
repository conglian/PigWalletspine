import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PSUserProperties {
  static const _channel = MethodChannel(
    'com.piggywallet.spinfun.pro/user_properties',
  );

  static Future<void> set(Map<String, String?> properties) async {
    if (properties.isEmpty ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('setUserProperties', properties);
    } on MissingPluginException {
      debugPrint('Firebase Analytics user properties channel unavailable');
    } on PlatformException catch (error) {
      debugPrint(
        'Firebase Analytics user properties update failed: ${error.code}',
      );
    }
  }
}
