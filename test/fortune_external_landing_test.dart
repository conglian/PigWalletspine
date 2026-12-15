import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSBase/PSTbaBar.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAdEntry.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/ps_WebKitView.dart';
import 'package:piggywalletspinearn/PSTool/ps_adjust_deep_link.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_landing.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_payout_tasks.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fixtures/fortune_ad_images.dart';

void main() {
  const adjust = MethodChannel('com.adjust.sdk/api');

  testWidgets(
    'in-app deep links close the FA WebView and select the destination',
    (tester) async {
      final originalWebView = WebViewPlatform.instance;
      final webView = _WebView();
      WebViewPlatform.instance = webView;
      if (originalWebView != null) {
        addTearDown(() => WebViewPlatform.instance = originalWebView);
      }
      final originalTab = PigTabController.currentIndex.value;
      addTearDown(() => PigTabController.switchTo(originalTab));
      final launcher = _Launcher();
      final originalLauncher = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = originalLauncher);
      final attributionLinks = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(adjust, (call) async {
        expect(call.method, 'processAndResolveDeeplink');
        final link = (call.arguments as Map)['deeplink'] as String;
        attributionLinks.add(link);
        return link;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(adjust, null));

      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: ValueListenableBuilder(
            valueListenable: PigTabController.currentIndex,
            builder: (_, index, _) => Text('Tab $index'),
          ),
        ),
      );
      const home = PigTabController.homeIndex;
      const quiz = PigTabController.quizIndex;
      const wheel = PigTabController.wheelIndex;
      const cash = PigTabController.cashIndex;
      for (final (path, origin, destination) in [
        ('home', wheel, home),
        ('quiz', cash, quiz),
        ('wheel', home, wheel),
        ('cash', quiz, cash),
        ('back', cash, cash),
        ('back', quiz, wheel),
      ]) {
        final appLink = 'piggywalletspinfunpro://$path?adj_t=test';
        final universalLink = 'https://piggywallet152.go.link/$path?adj_t=test';
        final intentLink =
            'intent:///$path?adj_t=test'
            '#Intent;scheme=piggywalletspinfunpro;package=com.piggywallet.spinfun.pro;'
            'S.browser_fallback_url=https%3A%2F%2Fplay.google.com%2Fstore;end';
        for (final (url, attribution) in [
          (appLink, appLink),
          (universalLink, universalLink),
          (intentLink, 'piggywalletspinfunpro:///$path?adj_t=test'),
        ]) {
          PigTabController.switchTo(origin);
          final ads = _LandingAds();
          addTearDown(ads.dispose);
          final session = PSFortuneLandingSession(
            placement: PSFortunePlacement.wheelRewardBanner,
            landingPage: Uri.parse('https://ads.example.test/landing'),
            taskId: '$path-offer',
          );
          final opened = openPSFortuneLanding(
            navigator: navigator.currentState!,
            ads: ads,
            session: session,
            title: 'FA offer',
          );
          await tester.pumpAndSettle();
          expect(find.byType(PSWebkitview), findsOneWidget);
          expect(
            await webView.navigate(appLink, isMainFrame: false),
            NavigationDecision.navigate,
          );
          expect(
            await webView.navigate('https://piggywallet152.go.link/kCC8p'),
            NavigationDecision.navigate,
          );
          expect(ads.finished, isEmpty);

          if (path == 'back' && origin != destination) {
            PigTabController.switchTo(destination);
          }
          final previousAttributionCount = attributionLinks.length;
          expect(await webView.navigate(url), NavigationDecision.prevent);
          await tester.pumpAndSettle();
          await opened;
          expect(find.byType(PSWebkitview), findsNothing);
          expect(find.text('Tab $destination'), findsOneWidget);
          expect(navigator.currentState!.canPop(), isFalse);
          expect(attributionLinks, hasLength(previousAttributionCount + 1));
          expect(attributionLinks.last, attribution);
          expect(ads.finished, [session]);
          expect(ads.externalReturns, [false]);
        }
      }
      expect(launcher.launched, isEmpty);
    },
  );

  testWidgets('external links wait for entry and close an active WebView', (
    tester,
  ) async {
    final originalWebView = WebViewPlatform.instance;
    WebViewPlatform.instance = _WebView();
    if (originalWebView != null) {
      addTearDown(() => WebViewPlatform.instance = originalWebView);
    }
    final originalTab = PigTabController.currentIndex.value;
    addTearDown(() => PigTabController.switchTo(originalTab));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Piggy Wallet')),
    );
    PigTabController.switchTo(PigTabController.homeIndex);

    final launchOnly = parsePSAdjustDeepLink('piggywalletspinfunpro://');
    expect(launchOnly, isNotNull);
    expect(psAppDeepLinkDestination(launchOnly!), isNull);

    final browserLink = parsePSAdjustDeepLink(
      'https://piggywallet152.go.link/quiz',
    )!;
    routePSExternalDeepLink(psAppDeepLinkDestination(browserLink)!);
    expect(PigTabController.currentIndex.value, PigTabController.homeIndex);
    PigTabController.enableExternalNavigation();
    expect(PigTabController.currentIndex.value, PigTabController.quizIndex);

    for (final (destination, tabIndex) in [
      (PSAppDeepLinkDestination.cash, PigTabController.cashIndex),
      (PSAppDeepLinkDestination.back, PigTabController.cashIndex),
    ]) {
      final opened = navigator.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => const PSWebkitview(
            url: 'https://ads.example.test/landing',
            title: 'FA offer',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PSWebkitview), findsOneWidget);

      routePSExternalDeepLink(destination);
      await tester.pumpAndSettle();
      await opened;
      expect(find.byType(PSWebkitview), findsNothing);
      expect(navigator.currentState!.canPop(), isFalse);
      expect(PigTabController.currentIndex.value, tabIndex);
    }
    routePSExternalDeepLink(PSAppDeepLinkDestination.back);
    expect(PigTabController.currentIndex.value, PigTabController.cashIndex);
  });

  testWidgets('only an explicit external return completes the FA landing', (
    tester,
  ) async {
    final webView = _WebView();
    final previousWebView = WebViewPlatform.instance;
    WebViewPlatform.instance = webView;
    if (previousWebView != null) {
      addTearDown(() => WebViewPlatform.instance = previousWebView);
    }
    final launcher = _Launcher();
    final previousLauncher = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = previousLauncher);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    final ads = _LandingAds();
    final session = PSFortuneLandingSession(
      placement: PSFortunePlacement.wheelRewardBanner,
      landingPage: Uri.parse('https://ads.example.test/landing'),
      taskId: 'external-offer',
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Wheel page')),
    );
    final opened = openPSFortuneLanding(
      navigator: navigator.currentState!,
      ads: ads,
      session: session,
      title: 'FA offer',
    );
    await tester.pumpAndSettle();
    final landing = find.byType(PSWebkitview);
    expect(landing, findsOneWidget);
    expect(ads.opened, [session]);

    _backgroundAndResume(tester);
    await tester.pumpAndSettle();
    expect(landing, findsOneWidget);
    expect(ads.finished, isEmpty);

    final external = 'https://play.google.com/store/apps/details?id=example';
    final decision = await webView.navigate(external);
    expect(decision, NavigationDecision.prevent);
    expect(launcher.launched, [
      (external, PreferredLaunchMode.externalApplication),
    ]);
    _backgroundAndResume(tester);
    await tester.pumpAndSettle();
    expect(landing, findsOneWidget);
    expect(ads.finished, isEmpty);

    // The platform may report successful launch after the app has already returned.
    launcher.result.complete(true);
    await tester.pumpAndSettle();
    await opened;
    expect(landing, findsNothing);
    expect(find.text('Wheel page'), findsOneWidget);
    expect(ads.finished, [session]);
    expect(ads.externalReturns, [true]);

    _backgroundAndResume(tester);
    await tester.pumpAndSettle();
    expect(ads.finished, [session]);
  });

  testWidgets(
    'payout keeps the offer rows on external return and the back deep link',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(adjust, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(adjust, null));
      final webView = _WebView();
      final previousWebView = WebViewPlatform.instance;
      WebViewPlatform.instance = webView;
      if (previousWebView != null) {
        addTearDown(() => WebViewPlatform.instance = previousWebView);
      }
      final launcher = _Launcher()..result.complete(true);
      final previousLauncher = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previousLauncher);

      final oldSink = psFortuneAnalyticsSink;
      final impressions = <(Object?, Object?)>[];
      psFortuneAnalyticsSink = (name, params) {
        if (name == 'fa_impression') {
          impressions.add((params['page'], params['task_num']));
        }
      };
      addTearDown(() => psFortuneAnalyticsSink = oldSink);
      final previousTab = PigTabController.currentIndex.value;
      PigTabController.switchTo(PigTabController.cashIndex);
      addTearDown(() => PigTabController.switchTo(previousTab));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      final ads = _PayoutLandingAds();
      addTearDown(ads.dispose);
      addTearDown(ads.payoutOffers.dispose);
      final bytes = base64Decode(fortunePngBase64);
      const iconSize = Size(40, 40);
      const quiz = PSFortunePlacement.quizIcon;
      const wheel = PSFortunePlacement.wheelIcon;
      for (final placement in [quiz, wheel]) {
        final active =
            ads.creative(placement) as ValueNotifier<PSFortuneCreative?>;
        active.value = PSFortuneCreative(
          placement: placement,
          imageBytes: bytes,
          landingPage: Uri.parse('https://ads.example.test/icon'),
          title: placement.name,
        );
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: PigTabController.currentIndex,
              builder: (context, index, _) => IndexedStack(
                index: index,
                children: [
                  const SizedBox.shrink(),
                  PSFortuneAdEntry(
                    placement: quiz,
                    tabIndex: 1,
                    size: iconSize,
                    ads: ads,
                  ),
                  PSFortuneAdEntry(
                    placement: wheel,
                    tabIndex: PigTabController.wheelIndex,
                    size: iconSize,
                    ads: ads,
                  ),
                  PSFortunePayoutTasks(
                    ads: ads,
                    onCompleted: (_) async => true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(impressions, [('cash', 'cash_task')]);
      expect(ads.verified, isEmpty);

      await tester.tap(find.byType(TextButton).first);
      await tester.pumpAndSettle();
      expect(find.byType(PSWebkitview), findsOneWidget);
      await webView.navigate(
        'https://play.google.com/store/apps/details?id=example',
      );
      _backgroundAndResume(tester);
      await tester.pumpAndSettle();
      expect(find.byType(PSWebkitview), findsNothing);
      expect(ads.finished.single.taskId, 'first');
      expect(ads.externalReturns, [true]);
      expect(find.text('Task first'), findsOneWidget);
      expect(find.text('Task second'), findsOneWidget);
      expect(impressions, [('cash', 'cash_task')]);
      expect(ads.verified, isEmpty);

      for (final (tabIndex, expectedCount) in [
        (1, 2),
        (PigTabController.wheelIndex, 3),
      ]) {
        PigTabController.switchTo(tabIndex);
        for (
          var attempt = 0;
          attempt < 30 && impressions.length < expectedCount;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
      }
      PigTabController.switchTo(PigTabController.cashIndex);
      await tester.pumpAndSettle();
      const expectedImpressions = [
        ('cash', 'cash_task'),
        ('quiz', 'quiz_icon'),
        ('wheel', 'wheel_icon'),
      ];
      expect(impressions, expectedImpressions);
      expect(ads.finished.single.taskId, 'first');
      expect(ads.verified, isEmpty);

      final secondOffer = find.text('Task second').evaluate().single;
      await tester.tap(find.byType(TextButton).last);
      await tester.pumpAndSettle();
      expect(find.byType(PSWebkitview), findsOneWidget);
      expect(
        await webView.navigate('piggywalletspinfunpro://back'),
        NavigationDecision.prevent,
      );
      await tester.pumpAndSettle();
      expect(PigTabController.currentIndex.value, PigTabController.cashIndex);
      expect(find.byType(PSWebkitview), findsNothing);
      expect(find.text('Task second').evaluate().single, same(secondOffer));
      expect(ads.finished.map((session) => session.taskId), [
        'first',
        'second',
      ]);
      expect(ads.externalReturns, [true, false]);
      expect(impressions, expectedImpressions);
      await tester.pumpWidget(const SizedBox.shrink());
    },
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

class _LandingAds extends PSFortuneAds {
  final opened = <PSFortuneLandingSession>[];
  final finished = <PSFortuneLandingSession>[];
  final externalReturns = <bool>[];

  @override
  void markLandingOpened(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
  }) => opened.add(session);

  @override
  Future<void> finishLanding(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
    bool fromExternalReturn = false,
  }) async {
    finished.add(session);
    externalReturns.add(fromExternalReturn);
  }
}

class _PayoutLandingAds extends _LandingAds {
  final verified = <String>[];

  @override
  final ValueNotifier<List<PSFortunePayoutOffer>> payoutOffers = ValueNotifier([
    _offer('first'),
    _offer('second'),
  ]);

  @override
  Future<void> verifyPayoutImpressions(
    Iterable<PSFortunePayoutOffer> offers,
    Future<bool> Function(String rewardId) onCompleted,
  ) async => verified.addAll(offers.map((offer) => offer.taskId));

  static PSFortunePayoutOffer _offer(String id) => PSFortunePayoutOffer(
    rewardId: id,
    taskId: id,
    landingPage: Uri.parse('https://ads.example.test/payout'),
    title: 'Task $id',
  );

  @override
  PSFortuneLandingSession beginPayoutClick(PSFortunePayoutOffer offer) =>
      PSFortuneLandingSession(
        placement: PSFortunePlacement.tasks,
        landingPage: offer.landingPage,
        taskId: offer.taskId,
        rewardId: offer.rewardId,
      );
}

class _Launcher extends UrlLauncherPlatform {
  final launched = <(String, PreferredLaunchMode)>[];
  final result = Completer<bool>();

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    launched.add((url, options.mode));
    return result.future;
  }
}

class _WebView extends WebViewPlatform {
  late _Navigation navigation;

  FutureOr<NavigationDecision> navigate(
    String url, {
    bool isMainFrame = true,
  }) =>
      navigation.handler(NavigationRequest(url: url, isMainFrame: isMainFrame));

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => navigation = _Navigation(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _WebViewWidget(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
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
