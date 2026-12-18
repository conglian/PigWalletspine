import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class FortuneWebView extends WebViewPlatform {
  FortuneWebView() {
    final previous = WebViewPlatform.instance;
    WebViewPlatform.instance = this;
    // The platform interface rejects assignment of null.
    if (previous != null) {
      addTearDown(() => WebViewPlatform.instance = previous);
    }
  }

  final loaded = <Uri>[];
  late _Navigation _navigation;

  FutureOr<NavigationDecision> navigate(
    String url, {
    bool isMainFrame = true,
  }) => _navigation.handler(
    NavigationRequest(url: url, isMainFrame: isMainFrame),
  );

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller(params, loaded);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _navigation = _Navigation(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _WebViewWidget(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params, this.loaded) : super.implementation();

  final List<Uri> loaded;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loaded.add(params.uri);
  }
}

class _Navigation extends PlatformNavigationDelegate {
  _Navigation(super.params) : super.implementation();

  late NavigationRequestCallback handler;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async => handler = onNavigationRequest;
}

class _WebViewWidget extends PlatformWebViewWidget {
  _WebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
