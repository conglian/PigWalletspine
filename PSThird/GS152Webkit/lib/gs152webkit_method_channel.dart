import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'gs152webkit_platform_interface.dart';

/// An implementation of [Gs152webkitPlatform] that uses method channels.
class MethodChannelGs152webkit extends Gs152webkitPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('gs152webkit');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }

  @override
  Future<bool> openBrowser(String url) async {
    try {
      return await methodChannel.invokeMethod<bool>('openBrowser', {
            'url': url,
          }) ??
          false;
    } on PlatformException catch (error) {
      debugPrint('GS152Webkit openBrowser failed: ${error.code}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
