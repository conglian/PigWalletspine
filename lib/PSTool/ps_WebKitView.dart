import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gs152webkit/gs152webkit.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';

import '../PSBase/PSTbaBar.dart';
import 'ps_adjust_deep_link.dart';

final _openPSWebViews = <_PSWebkitviewState>{};

int? _deepLinkTabIndex(PSAppDeepLinkDestination destination) =>
    switch (destination) {
      PSAppDeepLinkDestination.home => PigTabController.homeIndex,
      PSAppDeepLinkDestination.quiz => PigTabController.quizIndex,
      PSAppDeepLinkDestination.wheel => PigTabController.wheelIndex,
      PSAppDeepLinkDestination.cash => PigTabController.cashIndex,
      PSAppDeepLinkDestination.back => null,
    };

void routePSExternalDeepLink(PSAppDeepLinkDestination destination) {
  final tabIndex = _deepLinkTabIndex(destination);
  for (final webView in _openPSWebViews.toList().reversed) {
    if (webView._closeRoute()) break;
  }
  if (tabIndex != null) PigTabController.openExternalTab(tabIndex);
}

class PSWebkitview extends StatefulWidget {
  final String url;
  final String title;

  /// 外部应用打开成功且宿主经历离开前台、回到前台后触发。
  final VoidCallback? onExternalReturn;

  const PSWebkitview({
    super.key,
    required this.url,
    required this.title,
    this.onExternalReturn,
  });

  @override
  State<PSWebkitview> createState() => _PSWebkitviewState();
}

class _PSWebkitviewState extends State<PSWebkitview>
    with WidgetsBindingObserver {
  static const _externalDepartureWindow = Duration(seconds: 3);
  late final WebViewController _controller;
  final String TAG = "PSWebkitview";
  Timer? _externalDepartureTimer;
  Object? _externalLaunch;
  bool _externalOpened = false;
  bool _leftApp = false;

  @override
  void initState() {
    super.initState();
    _openPSWebViews.add(this);
    if (widget.onExternalReturn != null) {
      WidgetsBinding.instance.addObserver(this);
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url;
            "$TAG intercept: $url".log();

            if (request.isMainFrame) {
              final deepLink = parsePSWebViewDeepLink(url);
              if (deepLink != null) {
                if (_closeRoute()) {
                  unawaited(processPSAdjustDeepLink(deepLink.link));
                  final tabIndex = _deepLinkTabIndex(deepLink.destination);
                  if (tabIndex != null) PigTabController.switchTo(tabIndex);
                }
                return NavigationDecision.prevent;
              }
            }

            if (navRedirect(url)) {
              unawaited(urlJump(url));
              return NavigationDecision.prevent; // 拦截特殊 scheme，不加载
            }

            return NavigationDecision.navigate; // 正常加载
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  bool _closeRoute() {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    if (route?.isCurrent != true || navigator == null || !navigator.canPop()) {
      return false;
    }

    _clearExternalLaunch();
    navigator.pop();
    return true;
  }

  @override
  void dispose() {
    _openPSWebViews.remove(this);
    _externalDepartureTimer?.cancel();
    if (widget.onExternalReturn != null) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_externalLaunch == null) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _leftApp = true;
      _externalDepartureTimer?.cancel();
      _externalDepartureTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      _reportExternalReturn();
    }
  }

  void _reportExternalReturn() {
    if (!_leftApp ||
        !_externalOpened ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _clearExternalLaunch();
    widget.onExternalReturn?.call();
  }

  void _clearExternalLaunch() {
    _externalDepartureTimer?.cancel();
    _externalDepartureTimer = null;
    _externalLaunch = null;
    _externalOpened = false;
    _leftApp = false;
  }

  Future<void> urlJump(String url) async {
    if (!mounted || _externalLaunch != null) return;
    "$TAG==_jumpNext=canJump:$url=".log();
    final launch = widget.onExternalReturn == null ? null : Object();
    if (launch != null) {
      _externalLaunch = launch;
      // A later, unrelated background transition should not finish this ad.
      _externalDepartureTimer = Timer(
        _externalDepartureWindow,
        _clearExternalLaunch,
      );
    }
    var opened = false;
    try {
      if (url.startsWith("intent://")) {
        opened = await Gs152webkit().openBrowser(url);
      } else {
        String u_go = url;
        if (u_go.startsWith("market://details?id=")) {
          u_go = u_go.replaceAll(
            "market://details",
            "https://play.google.com/store/apps/details",
          );
        }
        opened = await launchUrl(
          Uri.parse(u_go),
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {
      // Keep the WebView open when the device cannot launch the destination.
    }
    if (!mounted || launch == null || !identical(_externalLaunch, launch)) {
      return;
    }
    if (!opened) {
      _clearExternalLaunch();
      return;
    }
    _externalOpened = true;
    _reportExternalReturn();
  }

  bool navRedirect(String uuuu) {
    if (uuuu.startsWith("market:") ||
        uuuu.startsWith("http://play.google.com/store/") ||
        uuuu.contains("lz_open_browser=1") ||
        uuuu.startsWith("https://play.google.com/store/") ||
        (uuuu.startsWith("intent://") && Platform.isAndroid) ||
        uuuu.endsWith(".apk")) {
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return PSWebkitScaffold(
      title: widget.title,
      child: WebViewWidget(controller: _controller),
    );
  }
}

class PSWebkitScaffold extends StatelessWidget {
  final String title;
  final Widget child;

  const PSWebkitScaffold({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        elevation: 0,
        leading: Navigator.canPop(context)
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
      ),
      body: SafeArea(child: child),
    );
  }
}
