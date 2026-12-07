import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_WebKitView.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  late _LandingWebView platform;

  setUp(() {
    final original = WebViewPlatform.instance;
    platform = _LandingWebView();
    WebViewPlatform.instance = platform;
    if (original != null) {
      addTearDown(() => WebViewPlatform.instance = original);
    }
  });

  testWidgets('only an accepted Android Intent can complete the return', (
    tester,
  ) async {
    var returns = 0;
    var accepted = false;
    var throwPlatformError = false;
    final launches = <String>[];
    const channel = MethodChannel('gs152webkit');
    const url = 'intent://offer#Intent;end';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'openBrowser');
      launches.add((call.arguments as Map)['url'] as String);
      if (throwPlatformError) throw PlatformException(code: 'launch_failed');
      return accepted;
    });

    await _showLanding(tester, () => returns++);
    // Exercise the Android-only launch path without depending on the host OS.
    final dynamic view = tester.state(find.byType(PSWebkitview));
    await view.urlJump(url);
    _backgroundAndResume(tester);
    expect(returns, 0);

    throwPlatformError = true;
    await view.urlJump(url);
    _backgroundAndResume(tester);
    expect(returns, 0);

    throwPlatformError = false;
    accepted = true;
    await view.urlJump(url);
    _backgroundAndResume(tester);
    expect(returns, 1);
    _backgroundAndResume(tester);
    expect(returns, 1);
    expect(launches, [url, url, url]);
  });

  testWidgets('stale external launches do not trigger return', (tester) async {
    var returns = 0;
    final original = UrlLauncherPlatform.instance;
    final delayedLaunch = Completer<bool>();
    final launcher = _Launcher()..result = delayedLaunch.future;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = original);
    await _showLanding(tester, () => returns++);

    const target = 'https://play.google.com/store/apps/details?id=example';
    expect(await platform.navigate(target), NavigationDecision.prevent);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    delayedLaunch.complete(true);
    await tester.pump();
    _backgroundAndResume(tester);
    expect(returns, 0);
    expect(launcher.launches, [target]);

    launcher.result = Future.value(true);
    await platform.navigate(target);
    await tester.pump();
    _backgroundAndResume(tester);
    expect(returns, 1);
    expect(launcher.launches, [target, target]);
  });
}

Future<void> _showLanding(WidgetTester tester, VoidCallback onReturn) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    MaterialApp(
      home: PSWebkitview(
        url: 'https://ads.example.test/landing',
        title: 'Landing',
        onExternalReturn: onReturn,
      ),
    ),
  );
}

void _backgroundAndResume(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

class _Launcher extends UrlLauncherPlatform {
  final launches = <String>[];
  late Future<bool> result;

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    launches.add(url);
    return result;
  }
}

class _LandingWebView extends WebViewPlatform {
  late _NavigationDelegate navigation;

  FutureOr<NavigationDecision> navigate(String url) {
    return navigation.onRequest(NavigationRequest(url: url, isMainFrame: true));
  }

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _WebViewController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => navigation = _NavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _WebViewWidget(params);
}

class _WebViewController extends PlatformWebViewController {
  _WebViewController(super.params) : super.implementation();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
}

class _NavigationDelegate extends PlatformNavigationDelegate {
  _NavigationDelegate(super.params) : super.implementation();

  late NavigationRequestCallback onRequest;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onRequest,
  ) async {
    this.onRequest = onRequest;
  }
}

class _WebViewWidget extends PlatformWebViewWidget {
  _WebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
