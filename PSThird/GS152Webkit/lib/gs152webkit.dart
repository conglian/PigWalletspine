
import 'gs152webkit_platform_interface.dart';

class Gs152webkit {
  Future<String?> getPlatformVersion() {
    return Gs152webkitPlatform.instance.getPlatformVersion();
  }

  /// 打开浏览器或 intent:// 链接。系统接受启动请求时返回 true。
  Future<bool> openBrowser(String url) {
    return Gs152webkitPlatform.instance.openBrowser(url);
  }
}
