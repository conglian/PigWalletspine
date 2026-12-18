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
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fixtures/fortune_ad_images.dart';
import 'fixtures/fortune_browser.dart';
import 'fixtures/fortune_webview.dart';

void main() {
  const adjust = MethodChannel('com.adjust.sdk/api');

  testWidgets('non-FA WebViews still handle in-app deep links', (tester) async {
    final webView = FortuneWebView();
    final originalTab = PigTabController.currentIndex.value;
    addTearDown(() => PigTabController.switchTo(originalTab));
    final launcher = FortuneBrowser();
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
        final opened = navigator.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => const PSWebkitview(
              url: 'https://example.test/game',
              title: 'Game',
            ),
          ),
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
        expect(navigator.currentState!.canPop(), isTrue);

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
      }
    }
    expect(launcher.launched, isEmpty);
  });

  testWidgets('external links wait for entry and close an active WebView', (
    tester,
  ) async {
    FortuneWebView();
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
            url: 'https://example.test/game',
            title: 'Game',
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

  testWidgets(
    'FA keeps the current WebView through a background trip and a mode change',
    (tester) async {
      final webView = FortuneWebView();
      final browser = FortuneBrowser();
      final ads = _LandingAds();
      addTearDown(ads.dispose);
      final originalTab = PigTabController.currentIndex.value;
      PigTabController.switchTo(PigTabController.wheelIndex);
      addTearDown(() => PigTabController.switchTo(originalTab));
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(adjust, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(adjust, null));
      final navigator = GlobalKey<NavigatorState>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('Game')),
      );
      final session = PSFortuneLandingSession(
        placement: PSFortunePlacement.wheelIcon,
        landingPage: Uri.parse('https://ads.example.test/offer?a=x%26y#test'),
        taskId: 'in-app-offer',
      );
      final landing = openPSFortuneLanding(
        navigator: navigator.currentState!,
        ads: ads,
        session: session,
        title: 'Wheel offer',
      );
      await tester.pumpAndSettle();
      expect(webView.loaded, [session.landingPage]);
      expect(find.text('Wheel offer'), findsOneWidget);

      ads.openLandingExternally = true;
      leaveForBrowser(tester);
      returnFromBrowser(tester);
      await tester.pumpAndSettle();
      expect(find.byType(PSWebkitview), findsOneWidget);
      expect(ads.opened, isEmpty);
      expect(ads.finished, isEmpty);
      expect(
        await webView.navigate('piggywalletspinfunpro://home'),
        NavigationDecision.prevent,
      );
      await tester.pumpAndSettle();
      await landing;
      expect(PigTabController.currentIndex.value, PigTabController.homeIndex);
      expect(find.byType(PSWebkitview), findsNothing);
      expect(browser.launched, isEmpty);
      expect(ads.finished, [session]);
      expect(ads.externalReturns, [false]);

      final next = PSFortuneLandingSession(
        placement: PSFortunePlacement.homeIcon,
        landingPage: Uri.parse('https://ads.example.test/new'),
        taskId: 'new-offer',
      );
      final nextLanding = openPSFortuneLanding(
        navigator: navigator.currentState!,
        ads: ads,
        session: next,
        title: 'Home offer',
      );
      await tester.pump();
      expect(browser.launched, [next.landingPage]);
      leaveForBrowser(tester);
      ads.openLandingExternally = false;
      returnFromBrowser(tester);
      await tester.pumpAndSettle();
      await nextLanding;
      expect(webView.loaded, [session.landingPage]);
      expect(ads.finished, [session, next]);
      expect(ads.externalReturns, [false, true]);
      expect(ads.canceled, isEmpty);
    },
  );

  testWidgets('returning from a store closes only its FA WebView once', (
    tester,
  ) async {
    final webView = FortuneWebView();
    final accepted = Completer<bool>();
    final browser = FortuneBrowser()..onLaunch = () => accepted.future;
    final ads = _LandingAds();
    addTearDown(ads.dispose);
    final session = PSFortuneLandingSession(
      placement: PSFortunePlacement.quizRewardBanner,
      landingPage: Uri.parse('https://ads.example.test/quiz'),
      taskId: 'quiz-offer',
    );
    final navigator = GlobalKey<NavigatorState>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Quiz page')),
    );
    final landing = openPSFortuneLanding(
      navigator: navigator.currentState!,
      ads: ads,
      session: session,
      title: 'Quiz offer',
    );
    await tester.pumpAndSettle();
    const store = 'https://play.google.com/store/apps/details?id=example';
    expect(await webView.navigate(store), NavigationDecision.prevent);
    await tester.pump();
    expect(browser.launched, [Uri.parse(store)]);
    leaveForBrowser(tester);
    returnFromBrowser(tester);
    await tester.pumpAndSettle();
    expect(ads.finished, isEmpty);
    expect(find.byType(PSWebkitview), findsOneWidget);

    // Another route may appear before the delayed launch result arrives.
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Text('Overlay')),
    );
    await tester.pumpAndSettle();
    accepted.complete(true);
    await tester.pumpAndSettle();
    await landing;
    expect(find.text('Overlay'), findsOneWidget);
    expect(find.byType(PSWebkitview, skipOffstage: false), findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Quiz page'), findsOneWidget);
    leaveForBrowser(tester);
    returnFromBrowser(tester);
    await tester.pumpAndSettle();
    expect(ads.finished, [session]);
    expect(ads.canceled, isEmpty);
  });

  testWidgets('FA launches the full URL outside the app and waits for return', (
    tester,
  ) async {
    final accepted = Completer<bool>();
    final browser = FortuneBrowser()..onLaunch = () => accepted.future;
    final ads = _LandingAds()..openLandingExternally = true;
    addTearDown(ads.dispose);
    final session = PSFortuneLandingSession(
      placement: PSFortunePlacement.wheelRewardBanner,
      landingPage: Uri.parse(
        'https://ads.example.test/landing?a=x%26y&b=2#test',
      ),
      taskId: 'external-offer',
    );
    final navigator = GlobalKey<NavigatorState>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Wheel page')),
    );
    final opened = openPSFortuneLanding(
      navigator: navigator.currentState!,
      ads: ads,
      session: session,
      title: 'Wheel offer',
    );
    await tester.pumpAndSettle();
    expect(browser.launched, [session.landingPage]);
    expect(find.byType(PSWebkitview), findsNothing);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(ads.opened, isEmpty);

    // The platform can deliver the result after a quick trip to the browser.
    leaveForBrowser(tester);
    returnFromBrowser(tester);
    await tester.pump();
    expect(ads.finished, isEmpty);
    accepted.complete(true);
    await tester.pumpAndSettle();
    await opened;
    expect(ads.opened, [session]);
    expect(ads.finished, [session]);
    expect(ads.externalReturns, [true]);
    expect(ads.canceled, isEmpty);

    leaveForBrowser(tester);
    returnFromBrowser(tester);
    await tester.pumpAndSettle();
    expect(ads.finished, [session]);
  });

  testWidgets('failed or canceled browser launches never verify the task', (
    tester,
  ) async {
    final browser = FortuneBrowser();
    final ads = _LandingAds()..openLandingExternally = true;
    addTearDown(ads.dispose);
    final navigator = GlobalKey<NavigatorState>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('Home')),
    );
    final delayed = Completer<bool>();
    for (final launch in <Future<bool> Function()>[
      () async => false,
      () async => throw PlatformException(code: 'launch_failed'),
      () async => true,
      () => delayed.future,
    ]) {
      browser.onLaunch = launch;
      final session = PSFortuneLandingSession(
        placement: PSFortunePlacement.homeIcon,
        landingPage: Uri.parse('https://ads.example.test/landing'),
      );
      final opening = openPSFortuneLanding(
        navigator: navigator.currentState!,
        ads: ads,
        session: session,
        title: 'Home offer',
      );
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 6));
      await opening;
      expect(ads.canceled.last, same(session));
    }
    delayed.complete(true);
    leaveForBrowser(tester);
    returnFromBrowser(tester);
    await tester.pumpAndSettle();
    expect(browser.launched, hasLength(4));
    expect(ads.canceled, hasLength(4));
    expect(ads.opened, isEmpty);
    expect(ads.finished, isEmpty);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(find.byType(PSWebkitview), findsNothing);
  });

  testWidgets(
    'payout keeps the offer rows on external return and the back deep link',
    (tester) async {
      final browser = FortuneBrowser();

      final oldSink = psFortuneAnalyticsSink;
      final impressions = <(Object?, Object?)>[];
      psFortuneAnalyticsSink = (name, params) {
        if (name == 'fa_impression') {
          impressions.add((params['page'], params['task_nun_string']));
        }
      };
      addTearDown(() => psFortuneAnalyticsSink = oldSink);
      final previousTab = PigTabController.currentIndex.value;
      PigTabController.switchTo(PigTabController.cashIndex);
      addTearDown(() => PigTabController.switchTo(previousTab));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      final ads = _PayoutLandingAds()..openLandingExternally = true;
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
      expect(browser.launched, [ads.payoutOffers.value.first.landingPage]);
      expect(find.byType(PSWebkitview), findsNothing);
      leaveForBrowser(tester);
      await tester.pump(const Duration(minutes: 2));
      expect(ads.finished, isEmpty);
      returnFromBrowser(tester);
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
      expect(browser.launched, hasLength(2));
      expect(find.byType(PSWebkitview), findsNothing);
      leaveForBrowser(tester);
      routePSExternalDeepLink(PSAppDeepLinkDestination.back);
      returnFromBrowser(tester);
      await tester.pumpAndSettle();
      expect(PigTabController.currentIndex.value, PigTabController.cashIndex);
      expect(find.byType(PSWebkitview), findsNothing);
      expect(find.text('Task second').evaluate().single, same(secondOffer));
      expect(ads.finished.map((session) => session.taskId), [
        'first',
        'second',
      ]);
      expect(ads.externalReturns, [true, true]);
      expect(impressions, expectedImpressions);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _LandingAds extends PSFortuneAds {
  final canceled = <PSFortuneLandingSession>[];
  @override
  void cancelLanding(PSFortuneLandingSession session) => canceled.add(session);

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
