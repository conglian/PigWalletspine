import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSBase/PSTbaBar.dart';
import 'package:piggywalletspinearn/PSDialog/PSDialog.dart';
import 'package:piggywalletspinearn/PSPigVC/PSPigCash.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAdEntry.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/PSPayoutForm.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_payout_tasks.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_reward_config.dart';
import 'package:piggywalletspinearn/PSTool/ps_img.dart';
import 'package:piggywalletspinearn/PSTool/ps_text.dart';
import 'package:piggywalletspinearn/main.dart' show trigger;
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'widget_test.dart' show host;

const _bannerPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGN4F5j9HwAGhQKq4jDeswAAAABJRU5ErkJggg==';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (placement, completed) in [
    (PSFortunePlacement.quizRewardBanner, true),
    (PSFortunePlacement.wheelRewardBanner, false),
  ]) {
    testWidgets(
      '${placement.name} closes the reward and checks the clicked task '
      '(completed: $completed)',
      (tester) => http.runWithClient(
        () => _testRewardBannerClick(tester, placement, completed),
        () => MockClient((_) async => http.Response('{}', 200)),
      ),
    );
  }

  testWidgets(
    'pending unmarked banner amounts use the Fortune schedule',
    (tester) => http.runWithClient(
      () => _testRewardBannerClick(
        tester,
        PSFortunePlacement.quizRewardBanner,
        true,
        legacyReward: true,
      ),
      () => MockClient((_) async => http.Response('{}', 200)),
    ),
  );

  for (final (converted, stage, dismissOffer) in [
    (false, 0, false),
    (false, 1, false),
    (false, 2, false),
    (true, 0, false),
    (false, 0, true),
  ]) {
    testWidgets(
      dismissOffer
          ? 'position 5 closes the picture without opening the landing page'
          : 'position 5 checks status and rewards stage $stage (converted: $converted)',
      (tester) => http.runWithClient(
        () => _testPositionFiveClick(
          tester,
          converted: converted,
          stage: stage,
          dismissOffer: dismissOffer,
        ),
        () => MockClient((_) async => http.Response('{}', 200)),
      ),
    );
  }

  testWidgets('position 1 moves from the first amount to the active review', (
    tester,
  ) async {
    await _prepareRewardDialog(tester);
    final provider = PSLocalProvider.instance;
    final threshold = PSNumberHelpers().intModel!.eqRange.first.toDouble();
    SharedPreferences.setMockInitialValues({
      provider.ps_dolas_numberName: threshold - 0.01,
      provider.ps_pig_levelName: 0,
      provider.ps_tx_ing_numberName: 1,
    });
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final prefs = await SharedPreferences.getInstance();
    await provider.init();

    final previousTab = PigTabController.currentIndex.value;
    PigTabController.switchTo(PigTabController.cashIndex);
    addTearDown(() => PigTabController.switchTo(previousTab));
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    final offer = _payoutOffer();
    final offerTitle = find.text(
      '${offer.title}(${offer.progress}/${offer.target})',
    );
    final ads = _PayoutDialogAds(offer)..shown.value = const [];
    addTearDown(ads.shown.dispose);
    await tester.pumpWidget(host(PSPigCash(fortuneAds: ads)));
    await tester.pumpAndSettle();
    expect(offerTitle, findsNothing);
    expect(ads.impressions, isEmpty);
    expect(ads.impressionStatusBatches, isEmpty);

    final regularCards = _withdrawalCards('ps_cash_bg_0');
    final reviewCard = _withdrawalCards('ps_cash_bg_1');
    final taskList = find.byType(PSFortunePayoutTasks);
    void expectOfferBetween(Finder before, Finder after) {
      expect(taskList, findsOneWidget);
      expect(offerTitle, findsOneWidget);
      final offerBounds = tester.getRect(taskList);
      expect(
        offerBounds.top,
        greaterThanOrEqualTo(tester.getRect(before).bottom),
      );
      expect(offerBounds.bottom, lessThanOrEqualTo(tester.getRect(after).top));
    }

    ads.shown.value = [offer];
    await tester.pumpAndSettle();
    expect(reviewCard, findsNothing);
    expectOfferBetween(regularCards.at(0), regularCards.at(1));
    expect(_payoutRewardIcon(taskList, 'ps_dolas_1'), findsOneWidget);
    final originalState = tester.state(taskList);
    expect(ads.impressions, [offer]);

    await prefs.setDouble(provider.ps_dolas_numberName, threshold);
    await prefs.setInt(provider.ps_pig_levelName, 1);
    await provider.init();
    await tester.pumpAndSettle();
    expect(reviewCard, findsOneWidget);
    expect(_payoutRewardIcon(taskList, 'ps_domand_s'), findsOneWidget);
    expect(_payoutRewardIcon(taskList, 'ps_dolas_1'), findsNothing);
    expect(
      tester.getRect(reviewCard).top,
      greaterThan(tester.getRect(regularCards.at(0)).bottom),
    );
    expectOfferBetween(reviewCard, regularCards.at(1));
    expect(tester.state(taskList), same(originalState));
    expect(ads.impressions, [offer]);

    final paymentChoices = find.descendant(
      of: find.byType(PSPaymentSelector),
      matching: find.byType(OutlinedButton),
    );
    await tester.tap(paymentChoices.at(1));
    await tester.pumpAndSettle();
    expect(reviewCard, findsNothing);
    expectOfferBetween(regularCards.at(0), regularCards.at(1));
    expect(tester.state(taskList), same(originalState));
    expect(ads.impressions, [offer]);

    PigTabController.switchTo(0);
    await tester.pumpAndSettle();
    ads.serverProgress = 2;
    PigTabController.switchTo(PigTabController.cashIndex);
    await tester.pumpAndSettle();
    expect(ads.impressionStatusBatches, isEmpty);
    expect(ads.impressions, [offer]);
    expect(offerTitle, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('payout impressions report once without querying visible tasks', (
    tester,
  ) async {
    await _prepareRewardDialog(tester);
    final events = _recordFortuneEvents();
    final first = _payoutOffer(progress: 0, creativeId: 'shared-creative');
    final second = _payoutOffer(
      progress: 2,
      suffix: '-second',
      creativeId: 'shared-creative',
    );
    final third = _payoutOffer(suffix: '-third', creativeId: 'shared-creative');
    final offers = [first, second, third];
    final ads = _PayoutDialogAds(first, payoutTaskCount: 3)
      ..shown.value = offers;
    addTearDown(ads.shown.dispose);
    final previousTab = PigTabController.currentIndex.value;
    PigTabController.switchTo(PigTabController.cashIndex);
    addTearDown(() => PigTabController.switchTo(previousTab));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pumpWidget(
      host(
        Scaffold(
          body: PSFortunePayoutTasks(
            ads: ads,
            onCompleted: (_) async => true,
            rewardStage: 2,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('${first.title}(0/3)'), findsOneWidget);
    expect(find.text('${second.title}(2/3)'), findsOneWidget);
    expect(find.text('${third.title}(1/3)'), findsOneWidget);
    expect(
      _payoutRewardIcon(find.byType(PSFortunePayoutTasks), 'ps_zhuan_smail'),
      findsNWidgets(3),
    );
    const visitEvents = [
      ('fa_chance', null, null),
      ('fa_impression', 'cash_task', 'cash'),
    ];
    expect(ads.impressions, offers);
    expect(ads.impressionStatusBatches, isEmpty);
    expect(events, visitEvents);

    PigTabController.switchTo(0);
    await tester.pumpAndSettle();
    PigTabController.switchTo(PigTabController.cashIndex);
    await tester.pumpAndSettle();
    expect(ads.impressions, offers);
    expect(ads.impressionStatusBatches, isEmpty);
    expect(events, [...visitEvents, ('fa_chance', null, null)]);

    final next = _payoutOffer(suffix: '-next');
    ads.shown.value = [next];
    await tester.pumpAndSettle();
    expect(ads.impressions, offers);
    expect(ads.impressionStatusBatches, isEmpty);
    expect(events, [...visitEvents, ('fa_chance', null, null)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('position 1 follows the native task at every eligible stage', (
    tester,
  ) async {
    await _prepareRewardDialog(tester);
    final provider = PSLocalProvider.instance;
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final previousTab = PigTabController.currentIndex.value;
    PigTabController.switchTo(PigTabController.cashIndex);
    addTearDown(() => PigTabController.switchTo(previousTab));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    final offer = _payoutOffer();
    final ads = _PayoutDialogAds(offer);
    addTearDown(ads.shown.dispose);
    final taskList = find.byKey(const ValueKey('fortune-payout-tasks'));
    for (final (stage, queued, ranking, progress, nativeTaskText) in [
      (
        1,
        false,
        99,
        0.1,
        'Almost done! Collect 20 more diamonds to finish review',
      ),
      (2, false, 99, 0.1, 'Security check in progress to protect your payout'),
      (2, true, 25, 10.0, "You're in line. Payouts are released in order"),
      (
        2,
        true,
        1,
        10.0,
        'Final Step！Complete the final task to release your cash',
      ),
    ]) {
      SharedPreferences.setMockInitialValues({
        provider.ps_pig_levelName: stage,
        provider.ps_dolas_numberName: PSNumberHelpers().intModel!.eqRange.first
            .toDouble(),
        provider.ps_pig_level_indexName: progress,
        provider.ps_tx_ing_statusName: queued,
        provider.ps_current_rankingName: ranking,
      });
      await provider.init();
      await tester.pumpWidget(host(PSPigCash(fortuneAds: ads)));
      await tester.pumpAndSettle();
      final nativeTask = find.byWidgetPredicate(
        (widget) =>
            widget is PSText && widget.text == PSLocale.tr(nativeTaskText),
      );
      expect(nativeTask, findsOneWidget);
      expect(taskList, findsOneWidget);
      expect(
        _payoutRewardIcon(
          taskList,
          stage == 1 ? 'ps_domand_s' : 'ps_zhuan_smail',
        ),
        findsOneWidget,
      );
      expect(
        find.text('${offer.title}(${offer.progress}/${offer.target})'),
        findsOneWidget,
      );
      expect(find.text(offer.description), findsOneWidget);
      expect(
        tester.getTopLeft(taskList).dy,
        greaterThan(tester.getBottomLeft(nativeTask).dy),
      );
      expect(ads.impressionStatusBatches, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'position 1 updates progress after landing and credits a diamond reward',
    (tester) => http.runWithClient(
      () => _testPayoutTaskReward(tester),
      () => MockClient((_) async => http.Response('{}', 200)),
    ),
  );

  testWidgets('the first eligible cash dialog skips its banner only once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final prefs = await SharedPreferences.getInstance();
    const seenKey = PSLocalProvider.cashRewardBannerSeenKey;
    await _prepareRewardDialog(tester);

    const wheel = PSFortunePlacement.wheelRewardBanner;
    const quiz = PSFortunePlacement.quizRewardBanner;
    Future<void> expectBanner(
      Widget dialog,
      PSFortunePlacement? placement,
    ) async {
      await tester.pumpWidget(host(dialog));
      await tester.pump();
      final banner = find.byType(PSFortuneAdEntry);
      if (placement == null) {
        expect(banner, findsNothing);
      } else {
        expect(banner, findsOneWidget);
        final entry = tester.widget<PSFortuneAdEntry>(banner);
        expect(entry.placement, placement);
        expect(entry.tabIndex, isNull);
        expect(entry.rewardStage, isNotNull);
        expect(tester.getSize(banner).height, 0);
      }
    }

    for (final (widget, placement) in [
      (const PSPopAwardToolDialog(type: .quiz, isGuide: true, award: 1), null),
      (
        const PSPopAwardToolDialog(type: .apple, isGuide: false, award: 1),
        null,
      ),
      (
        const PSPopAwardToolDialog(type: .buble, isGuide: false, award: 1),
        null,
      ),
      (
        PSPopWheelAwaradDialog(
          type: .wheel,
          is_wheel: false,
          is_rv: false,
          award: 1,
        ),
        wheel,
      ),
      (
        PSPopWheelAwaradDialog(
          type: .quiz,
          is_wheel: false,
          is_rv: false,
          award: 1,
        ),
        quiz,
      ),
      (
        PSPopWheelAwaradDialog(
          type: .buble,
          is_wheel: false,
          is_rv: false,
          award: 1,
        ),
        null,
      ),
    ]) {
      await expectBanner(widget, placement);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(prefs.getBool(seenKey), isNot(true));

    final cashDialog = find.byType(PSPopAwardToolDialog);
    await expectBanner(
      const PSPopAwardToolDialog(type: .wheel, isGuide: false, award: 1),
      null,
    );
    final firstState = tester.state(cashDialog);
    await prefs.reload();
    expect(prefs.getBool(seenKey), isTrue);
    await expectBanner(
      const PSPopAwardToolDialog(type: .wheel, isGuide: false, award: 2),
      null,
    );
    expect(tester.state(cashDialog), same(firstState));
    await tester.pumpWidget(const SizedBox.shrink());

    await expectBanner(
      const PSPopAwardToolDialog(type: .quiz, isGuide: false, award: 1),
      quiz,
    );
    await tester.pumpWidget(const SizedBox.shrink());

    SharedPreferences.setMockInitialValues({seenKey: true});
    await expectBanner(
      const PSPopAwardToolDialog(type: .wheel, isGuide: false, award: 1),
      wheel,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'loaded cash banners keep Close above the Android navigation bar',
    (tester) async {
      await http.runWithClient(
        () => _testLoadedCashBannerBounds(tester),
        () => MockClient((_) async => http.Response('{}', 200)),
      );
    },
  );
}

Finder _payoutRewardIcon(Finder tasks, String asset) => find.descendant(
  of: tasks,
  matching: find.byWidgetPredicate(
    (widget) => widget is PSImg && widget.name == asset,
  ),
);

Finder _withdrawalCards(String background) {
  final image = PSDImg(background).image;
  return find.byWidgetPredicate((widget) {
    final decoration = widget is Container ? widget.decoration : null;
    return decoration is BoxDecoration && decoration.image?.image == image;
  });
}

Future<void> _prepareRewardDialog(WidgetTester tester) async {
  await tester.runAsync(() async {
    await PSLocale.initialize(const Locale('en', 'US'));
    await PSNumberHelpers().initNumberModel();
    await PSFortuneRewardConfig.instance.ensureLoaded();
  });
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const deviceInfo = MethodChannel('flutter_tba_info');
  messenger.setMockMethodCallHandler(deviceInfo, (_) async => 'test');
  addTearDown(() => messenger.setMockMethodCallHandler(deviceInfo, null));
}

Future<void> _testPayoutTaskReward(WidgetTester tester) async {
  await _prepareRewardDialog(tester);
  final events = _recordFortuneEvents();
  const stage = 1;
  final balance = PSNumberHelpers().intModel!.eqRange.first.toDouble();
  const progress = 0.1;
  final provider = PSLocalProvider.instance;
  SharedPreferences.setMockInitialValues({
    provider.ps_dolas_numberName: balance,
    provider.ps_dolas_old_numberName: balance,
    provider.ps_pig_levelName: stage,
    provider.ps_pig_level_indexName: progress,
    provider.ps_tx_ing_numberName: 3,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  await provider.init();
  await trigger.init();
  _mockFortuneRewardPlugins(stage);

  final offer = _payoutOffer();
  final ads = _PayoutDialogAds(offer)..shown.value = const [];
  addTearDown(ads.shown.dispose);
  final previousWebView = WebViewPlatform.instance;
  final webView = _TestWebViewPlatform();
  WebViewPlatform.instance = webView;
  if (previousWebView != null) {
    addTearDown(() => WebViewPlatform.instance = previousWebView);
  }
  final previousTab = PigTabController.currentIndex.value;
  PigTabController.switchTo(0);
  addTearDown(() => PigTabController.switchTo(previousTab));
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

  await tester.pumpWidget(
    host(
      Scaffold(
        body: PSPigCash(fortuneAds: ads),
        bottomNavigationBar: const SizedBox(height: 104),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(ads.impressions, isEmpty);
  expect(events, isEmpty);

  PigTabController.switchTo(PigTabController.cashIndex);
  await tester.pumpAndSettle();
  expect(
    find.text('${offer.title}(${offer.progress}/${offer.target})'),
    findsNothing,
  );
  expect(events, [('fa_chance', null, null)]);

  ads.shown.value = [offer];
  await tester.pumpAndSettle();
  expect(ads.impressions, isEmpty);
  expect(events, [('fa_chance', null, null)]);
  final go = find.descendant(
    of: find.byKey(const ValueKey('fortune-payout-tasks')),
    matching: find.byType(TextButton),
  );
  await tester.ensureVisible(go);
  await tester.pumpAndSettle();
  expect(ads.impressions, [offer]);
  expect(events, [
    ('fa_chance', null, null),
    ('fa_impression', 'cash_task', 'cash'),
  ]);
  final scrollable = find
      .ancestor(of: go, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(scrollable).position;
  position.jumpTo(position.minScrollExtent);
  await tester.pumpAndSettle();
  await tester.ensureVisible(go);
  await tester.pumpAndSettle();
  expect(ads.impressionStatusBatches, isEmpty);
  expect(ads.impressions, [offer]);
  expect(events, [
    ('fa_chance', null, null),
    ('fa_impression', 'cash_task', 'cash'),
  ]);

  await tester.tap(go);
  await tester.pumpAndSettle();
  expect(ads.clicks, [offer]);
  expect(webView.loadedPages, [offer.landingPage]);
  expect(ads.statusQueries, isEmpty);
  expect(events, [
    ('fa_chance', null, null),
    ('fa_impression', 'cash_task', 'cash'),
    ('fa_click', 'cash_task', 'cash'),
  ]);

  ads.serverProgress = 2;
  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pumpAndSettle();
  expect(ads.statusQueries, [offer.taskId]);
  expect(find.text('${offer.title}(2/${offer.target})'), findsOneWidget);
  expect(go, findsOneWidget);
  expect(find.byType(PSPoGetAwardDog), findsNothing);
  expect(provider.ps_pig_level_index, progress);

  await tester.tap(go);
  await tester.pumpAndSettle();
  expect(ads.statusQueries, [offer.taskId]);
  ads.completeTask = true;
  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pumpAndSettle();
  expect(ads.statusQueries, [offer.taskId, offer.taskId]);
  expect(ads.impressionStatusBatches, isEmpty);
  final popup = find.byType(PSPoGetAwardDog);
  expect(popup, findsOneWidget);
  final reward = tester.widget<PSPoGetAwardDog>(popup);
  expect(reward.pigLevel, stage);
  expect(reward.award, inInclusiveRange(2, 3));
  expect(provider.ps_pig_level_index, closeTo(progress + reward.award, 1e-9));
  expect(provider.ps_dolas_number, balance);
  expect(await provider.hasCreditedFortuneReward(offer.rewardId), isTrue);

  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  expect(ads.impressions, [offer]);
  expect(
    find.text('${offer.title}(${offer.target}/${offer.target})'),
    findsOneWidget,
  );
  expect(go, findsNothing);
  await tester.pumpWidget(const SizedBox.shrink());
}

Future<void> _testLoadedCashBannerBounds(WidgetTester tester) async {
  await _prepareRewardDialog(tester);
  SharedPreferences.setMockInitialValues({
    PSLocalProvider.cashRewardBannerSeenKey: true,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  await PSLocalProvider.instance.init();

  const insets = FakeViewPadding(top: 24, bottom: 48);
  tester.view.devicePixelRatio = 1;
  tester.view.viewPadding = insets;
  tester.view.padding = insets;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewPadding);
  addTearDown(tester.view.resetPadding);

  final image = base64Decode(_bannerPng);
  for (final height in [480.0, 568.0, 667.0]) {
    tester.view.physicalSize = Size(320, height);
    final safeArea = Rect.fromLTRB(
      0,
      insets.top,
      320,
      height - insets.bottom,
    ).inflate(0.01);
    for (final (type, placement) in [
      (AwardType.wheel, PSFortunePlacement.wheelRewardBanner),
      (AwardType.quiz, PSFortunePlacement.quizRewardBanner),
    ]) {
      final active =
          PSFortuneAds.instance.creative(placement)
              as ValueNotifier<PSFortuneCreative?>;
      final previous = active.value;
      active.value = PSFortuneCreative(
        placement: placement,
        imageBytes: image,
        title: 'Healthy banner',
        landingPage: Uri.parse('https://ads.example.test/fixture'),
      );
      addTearDown(() => active.value = previous);
      Object? result;
      await tester.pumpWidget(
        host(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await context.tipShow(
                    PSPopAwardToolDialog(type: type, isGuide: false, award: 5),
                  );
                },
                child: const Text('Open award'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open award'));
      await tester.pumpAndSettle();
      await _decodeBannerImage(tester, find.byType(PSFortuneAdEntry), image);
      await tester.pumpAndSettle();

      final banner = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.label == 'Healthy banner',
      );
      final close = find.ancestor(
        of: find.byWidgetPredicate(
          (widget) => widget is PSImg && widget.name == 'ps_whine_close',
        ),
        matching: find.byType(ParticleButton),
      );
      final reason = '320x${height.toInt()} ${type.name}';
      expect(banner, findsOneWidget, reason: reason);
      expect(close.hitTestable(), findsOneWidget, reason: reason);
      final closeRect = tester.getRect(close);
      final bannerRect = tester.getRect(banner);
      for (final rect in [closeRect, bannerRect]) {
        expect(
          safeArea.contains(rect.topLeft) &&
              safeArea.contains(rect.bottomRight),
          isTrue,
          reason: '$reason $rect outside $safeArea',
        );
      }
      expect(closeRect.top, greaterThan(bannerRect.bottom), reason: reason);
      await tester.tapAt(closeRect.center);
      await tester.pumpAndSettle();
      expect(result, 0, reason: reason);
      expect(find.byType(PSPopAwardToolDialog), findsNothing, reason: reason);

      active.value = previous;
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }
}

Future<void> _decodeBannerImage(
  WidgetTester tester,
  Finder entry,
  Uint8List image,
) async {
  final context = tester.element(entry);
  final width = tester.widget<PSFortuneAdEntry>(entry).size.width;
  final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).ceil();
  await tester.runAsync(
    () => precacheImage(
      ResizeImage.resizeIfNeeded(cacheWidth, null, MemoryImage(image)),
      context,
    ),
  );
}

Future<void> _testPositionFiveClick(
  WidgetTester tester, {
  required bool converted,
  required int stage,
  required bool dismissOffer,
}) async {
  await _prepareRewardDialog(tester);
  final events = _recordFortuneEvents();
  const placement = PSFortunePlacement.homeIcon;
  const taskId = 'first-icon-task';
  const balance = 12.75;
  const progress = 0.1;
  final provider = PSLocalProvider.instance;
  SharedPreferences.setMockInitialValues({
    provider.ps_dolas_numberName: balance,
    provider.ps_dolas_old_numberName: balance,
    provider.ps_pig_levelName: stage,
    provider.ps_pig_level_indexName: progress,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  await provider.init();
  await trigger.init();
  _mockFortuneRewardPlugins(stage);
  final ads = _DialogAds();
  addTearDown(ads.shown.dispose);
  final webView = _TestWebViewPlatform();
  final previousWebView = WebViewPlatform.instance;
  WebViewPlatform.instance = webView;
  if (previousWebView != null) {
    addTearDown(() => WebViewPlatform.instance = previousWebView);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    host(
      Center(
        child: PSFortuneAdEntry(
          placement: placement,
          size: const Size(47, 45),
          ads: ads,
        ),
      ),
    ),
  );
  final icon = find.byType(PSFortuneAdEntry);
  final image = base64Decode(_bannerPng);
  await _decodeBannerImage(tester, icon, image);
  if (!converted) {
    await tester.runAsync(
      () => precacheImage(MemoryImage(image), tester.element(icon)),
    );
  }
  final landing = Uri.parse('https://ads.example.test/landing');
  PSFortuneCreative offer({required bool converted, required String id}) =>
      PSFortuneCreative(
        placement: placement,
        imageBytes: image,
        landingPage: id == taskId
            ? landing
            : landing.replace(path: '/new-offer'),
        title: 'Icon offer',
        taskId: id,
        popupImageBytes: converted ? null : image,
      );
  final clicked = offer(converted: converted, id: taskId);
  final refreshed = offer(converted: !converted, id: 'replacement-task');
  ads.shown.value = clicked;
  ads.replacement = dismissOffer ? null : refreshed;
  await tester.pumpAndSettle();
  expect(ads.impressions, [clicked]);
  expect(ads.statusQueries, isEmpty);
  const impression = ('fa_impression', 'home_icon', 'home');
  const click = ('fa_click', 'home_icon', 'home');
  const iconEvents = [('fa_chance', null, null), impression];
  expect(events, iconEvents);

  await tester.tap(icon);
  await tester.pumpAndSettle();
  expect(ads.clicks, [clicked]);
  expect(ads.statusQueries, isEmpty);
  expect(ads.refreshes, isEmpty);
  final openingEvents = [
    ...iconEvents,
    click,
    if (!converted) ...[('fa_chance', null, null), impression],
  ];
  expect(events, openingEvents);
  if (!converted) {
    expect(webView.loadedPages, isEmpty);
    expect(find.text('5s'), findsOneWidget);
    expect(find.byType(CloseButton), findsNothing);
    if (dismissOffer) {
      await tester.pump(const Duration(seconds: 5));
      expect(webView.loadedPages, isEmpty);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('5s'), findsNothing);
      expect(webView.loadedPages, isEmpty);
      expect(ads.statusQueries, isEmpty);
      expect(ads.canceled, hasLength(1));
      expect(ads.opened, isEmpty);
      expect(ads.shown.value, same(clicked));
      expect(ads.impressions, [clicked]);
      expect(provider.ps_dolas_number, balance);
      expect(events, openingEvents);

      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('5s'), findsOneWidget);
      expect(ads.clicks, [clicked, clicked]);
      expect(events, [...openingEvents, click, ('fa_chance', null, null)]);
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }
    final artwork = find.ancestor(
      of: find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      ),
      matching: find.byType(InkWell),
    );
    expect(artwork, findsOneWidget);
    await tester.tap(artwork);
    await tester.pumpAndSettle();
  }
  expect(webView.loadedPages, [landing]);
  expect(ads.opened, hasLength(1));
  expect(ads.statusQueries, isEmpty);
  final landingEvents = [...openingEvents, if (!converted) click];
  expect(events, landingEvents);
  ads.taskStatus.complete(true);
  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pumpAndSettle();
  expect(ads.statusQueries, [taskId]);
  final success = find.byType(PSPoGetAwardDog);
  expect(success, findsOneWidget);
  final reward = tester.widget<PSPoGetAwardDog>(success);
  final range = switch (stage) {
    0 => (5, 10),
    1 => (2, 3),
    _ => (1, 2),
  };
  expect(reward.pigLevel, stage);
  expect(reward.award, inInclusiveRange(range.$1, range.$2));
  expect(
    provider.ps_dolas_number,
    closeTo(balance + (stage == 0 ? reward.award : 0), 1e-9),
  );
  expect(
    provider.ps_pig_level_index,
    closeTo(progress + (stage == 0 ? 0 : reward.award), 1e-9),
  );
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
  expect(ads.refreshes, [clicked]);
  expect(ads.shown.value, same(refreshed));
  expect(ads.impressions, [clicked]);
  expect(events, landingEvents);
  await tester.pumpWidget(const SizedBox.shrink());
}

void _mockFortuneRewardPlugins(int stage) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  messenger.setMockMethodCallHandler(notifications, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(notifications, null));
  final skin = ['pink', 'blue', 'golden'][stage];
  final atlasPath = 'assets/spine/$skin/skeleton.atlas';
  final atlasLoad = Completer<ByteData?>();
  rootBundle.evict(atlasPath);
  messenger.setMockMessageHandler('flutter/assets', (message) {
    if (const StringCodec().decodeMessage(message) == atlasPath) {
      return atlasLoad.future;
    }
    return messenger.delegate.send('flutter/assets', message);
  });
  addTearDown(() {
    messenger.setMockMessageHandler('flutter/assets', null);
    rootBundle.evict(atlasPath);
  });
}

Future<void> _testRewardBannerClick(
  WidgetTester tester,
  PSFortunePlacement placement,
  bool completed, {
  bool legacyReward = false,
}) async {
  await _prepareRewardDialog(tester);
  final events = _recordFortuneEvents();
  const entryKey = ValueKey('reward banner');
  const size = Size(160, 64);
  const balance = 12.75;
  final provider = PSLocalProvider.instance;
  SharedPreferences.setMockInitialValues({
    provider.ps_dolas_numberName: balance,
    provider.ps_dolas_old_numberName: balance,
    provider.ps_pig_levelName: 0,
    provider.ps_pig_level_indexName: 0.1,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  await provider.init();
  await trigger.init();
  _mockFortuneRewardPlugins(0);

  final ads = _DialogAds()..legacyReward = legacyReward;
  int? result;
  addTearDown(ads.shown.dispose);
  final webView = _TestWebViewPlatform();
  final previousWebView = WebViewPlatform.instance;
  WebViewPlatform.instance = webView;
  if (previousWebView != null) {
    addTearDown(() => WebViewPlatform.instance = previousWebView);
  }
  final previousTab = PigTabController.currentIndex.value;
  PigTabController.currentIndex.value = 0;
  addTearDown(() => PigTabController.currentIndex.value = previousTab);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

  await tester.pumpWidget(
    host(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<int>(
                context: context,
                builder: (_) => Dialog(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Rewards'),
                      PSFortuneAdEntry(
                        key: entryKey,
                        placement: placement,
                        size: size,
                        padding: const EdgeInsets.only(top: 8),
                        ads: ads,
                        rewardStage: 0,
                      ),
                    ],
                  ),
                ),
              );
            },
            child: const Text('Open reward'),
          ),
        ),
      ),
    ),
  );
  final image = base64Decode(_bannerPng);
  PSFortuneCreative offer(String id, String title) => PSFortuneCreative(
    placement: placement,
    imageBytes: image,
    landingPage: Uri.parse('https://ads.example.test/$id'),
    title: title,
    taskId: id,
  );
  final clicked = offer('first-task', 'First offer');
  final replacement = offer('second-task', 'Second offer');
  ads.replacement = replacement;
  ads.shown.value = clicked;
  final launcher = find.text('Open reward');
  await tester.runAsync(
    () => precacheImage(
      ResizeImage(MemoryImage(image), width: size.width.toInt()),
      tester.element(launcher),
    ),
  );
  await tester.tap(launcher);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
  final entry = find.byKey(entryKey);
  Finder banner(PSFortuneCreative creative) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics && widget.properties.label == creative.title,
  );
  expect(tester.getSize(entry).height, size.height + 8);
  expect(banner(clicked), findsOneWidget);
  expect(ModalRoute.of(tester.element(entry))!.animation!.isCompleted, isFalse);
  expect(ads.statusQueries, isEmpty);

  await tester.tap(banner(clicked));
  expect(webView.loadedPages, isEmpty);
  await tester.pumpAndSettle();
  expect(result, PSFortuneAdEntry.rewardLandingResult);
  expect(find.byKey(entryKey, skipOffstage: false), findsNothing);
  expect(ads.clicks, [clicked]);
  expect(ads.opened.single.rewardStage, 0);
  expect(ads.opened.single.rewardConfigKey, PSFortuneRewardConfig.remoteKey);
  final configuredReward = ads.opened.single.rewardAmount!;
  expect(configuredReward, inInclusiveRange(5, 10));
  expect(webView.loadedPages, [clicked.landingPage]);
  expect(ads.refreshes, isEmpty);
  expect(ads.statusQueries, isEmpty);
  expect(ads.impressions, [clicked]);
  expect(provider.ps_dolas_number, balance);
  final expectedTaskNum = placement == PSFortunePlacement.quizRewardBanner
      ? 'wheelpop_banner'
      : 'quizpop_banner';
  expect(events, [
    ('fa_chance', null, null),
    ('fa_impression', expectedTaskNum, 'pop'),
    ('fa_click', expectedTaskNum, 'pop'),
  ]);

  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pumpAndSettle();
  expect(ads.statusQueries, [clicked.taskId]);
  expect(banner(clicked), findsNothing);
  expect(banner(replacement), findsNothing);
  expect(ads.impressions, [clicked]);
  expect(provider.ps_dolas_number, balance);

  ads.taskStatus.complete(completed);
  await tester.pumpAndSettle();
  if (completed) {
    final award = tester.widget<PSPoGetAwardDog>(find.byType(PSPoGetAwardDog));
    expect(
      award.award,
      legacyReward ? inInclusiveRange(5, 10) : configuredReward,
    );
    expect(award.pigLevel, 0);
    expect(provider.ps_dolas_number, balance + award.award);
    expect(await provider.hasCreditedFortuneReward(clicked.taskId!), isTrue);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  } else {
    expect(find.byType(PSPoGetAwardDog), findsNothing);
    expect(provider.ps_dolas_number, balance);
  }
  expect(ads.refreshes, [clicked]);

  await tester.tap(find.text('Open reward'));
  await tester.pumpAndSettle();
  expect(banner(replacement), findsOneWidget);
  expect(ads.impressions, [clicked]);
  expect(ads.verified, isEmpty);
  expect(ads.statusQueries, [clicked.taskId]);
  await tester.pumpWidget(const SizedBox.shrink());
}

List<(String, Object?, Object?)> _recordFortuneEvents() {
  final events = <(String, Object?, Object?)>[];
  final previous = psFortuneAnalyticsSink;
  psFortuneAnalyticsSink = (name, details) {
    events.add((name, details['task_num'], details['page']));
  };
  addTearDown(() => psFortuneAnalyticsSink = previous);
  return events;
}

class _DialogAds extends PSFortuneAds {
  final shown = ValueNotifier<PSFortuneCreative?>(null);
  final impressions = <PSFortuneCreative>[];
  final clicks = <PSFortuneCreative>[];
  final refreshes = <PSFortuneCreative>[];
  final statusQueries = <String>[];
  final opened = <PSFortuneLandingSession>[];
  final canceled = <PSFortuneLandingSession>[];
  final taskStatus = Completer<bool>();
  PSFortuneCreative? replacement;
  bool legacyReward = false;
  final verified = <PSFortuneCreative>[];

  @override
  ValueNotifier<PSFortuneCreative?> creative(PSFortunePlacement placement) =>
      shown;

  @override
  Future<void> verifyCreativeImpression(
    PSFortuneCreative creative, {
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
    bool fromPopup = false,
  }) async => verified.add(creative);

  @override
  Future<void> reportImpression(PSFortuneCreative creative) async =>
      impressions.add(creative);

  @override
  PSFortuneLandingSession? beginCreativeClick(
    PSFortuneCreative creative, {
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
  }) {
    if (!identical(shown.value, creative)) return null;
    clicks.add(creative);
    return PSFortuneLandingSession(
      placement: creative.placement,
      landingPage: creative.landingPage,
      taskId: creative.taskId,
      rewardId: creative.taskId,
      rewardStage: rewardStage,
      rewardAmount: rewardAmount,
      rewardConfigKey: rewardConfigKey,
    );
  }

  @override
  void cancelLanding(PSFortuneLandingSession session) {
    canceled.add(session);
  }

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
    final clicked = shown.value!;
    statusQueries.add(session.taskId!);
    if (await taskStatus.future) {
      await onCompleted?.call(
        PSFortuneRewardRequest(
          rewardId: session.rewardId!,
          taskId: session.taskId!,
          placement: session.placement,
          rewardStage: session.rewardStage,
          rewardAmount: legacyReward ? 28 : session.rewardAmount,
          rewardConfigKey: legacyReward ? null : session.rewardConfigKey,
        ),
      );
    }
    refreshes.add(clicked);
    shown.value = replacement;
  }
}

PSFortunePayoutOffer _payoutOffer({
  int progress = 1,
  bool completed = false,
  String suffix = '',
  String? creativeId,
}) => PSFortunePayoutOffer(
  rewardId: 'payout-reward-id$suffix',
  taskId: 'payout-task-id$suffix',
  landingPage: Uri.parse('https://ads.example.test/payout'),
  title: 'FA task from the withdrawal page',
  description: 'Complete this offer to earn a reward',
  progress: completed ? 3 : progress,
  target: 3,
  completed: completed,
  creativeId: creativeId,
);

class _PayoutDialogAds extends PSFortuneAds {
  _PayoutDialogAds(PSFortunePayoutOffer offer, {this.payoutTaskCount = 1})
    : shown = ValueNotifier([offer]);

  @override
  final int payoutTaskCount;
  final ValueNotifier<List<PSFortunePayoutOffer>> shown;
  final impressions = <PSFortunePayoutOffer>[];
  final impressionStatusBatches = <List<String>>[];
  final clicks = <PSFortunePayoutOffer>[];
  final statusQueries = <String>[];
  final _partnerImpressedIds = <String>{};
  Set<String>? _initialRewardIds;
  int? serverProgress;
  bool completeTask = false;

  @override
  ValueNotifier<List<PSFortunePayoutOffer>> get payoutOffers => shown;

  @override
  bool claimFirstPayoutImpression(PSFortunePayoutOffer offer) {
    final initialIds = _initialRewardIds ??= shown.value
        .map((offer) => offer.rewardId)
        .toSet();
    return initialIds.contains(offer.rewardId) &&
        _partnerImpressedIds.add(offer.rewardId);
  }

  @override
  Future<void> reportPayoutImpression(PSFortunePayoutOffer offer) async =>
      impressions.add(offer);

  @override
  PSFortuneLandingSession? beginPayoutClick(PSFortunePayoutOffer offer) {
    clicks.add(offer);
    return PSFortuneLandingSession(
      placement: PSFortunePlacement.tasks,
      landingPage: offer.landingPage,
      taskId: offer.taskId,
      rewardId: offer.rewardId,
    );
  }

  @override
  void markLandingOpened(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
  }) {}

  @override
  Future<void> finishLanding(
    PSFortuneLandingSession session, {
    Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
    bool fromExternalReturn = false,
  }) async {
    final offer = shown.value.single;
    statusQueries.add(session.taskId!);
    if (completeTask &&
        !offer.completed &&
        await onCompleted!(
          PSFortuneRewardRequest(
            rewardId: session.rewardId!,
            taskId: session.taskId!,
            placement: session.placement,
          ),
        )) {
      shown.value = [_payoutOffer(completed: true)];
    } else {
      _applyServerProgress(serverProgress);
    }
  }

  @override
  Future<void> verifyPayoutImpressions(
    Iterable<PSFortunePayoutOffer> offers,
    Future<bool> Function(String rewardId) onCompleted,
  ) async =>
      impressionStatusBatches.add(offers.map((offer) => offer.taskId).toList());

  void _applyServerProgress(int? progress) {
    if (progress != null &&
        shown.value.isNotEmpty &&
        !shown.value.single.completed) {
      shown.value = [_payoutOffer(progress: progress)];
    }
  }
}

class _TestWebViewPlatform extends WebViewPlatform {
  final loadedPages = <Uri>[];

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _TestWebViewController(params, loadedPages);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _TestNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _TestWebViewWidget(params);
}

class _TestWebViewController extends PlatformWebViewController {
  _TestWebViewController(super.params, this.loadedPages)
    : super.implementation();

  final List<Uri> loadedPages;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async =>
      loadedPages.add(params.uri);
}

class _TestNavigationDelegate extends PlatformNavigationDelegate {
  _TestNavigationDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}
}

class _TestWebViewWidget extends PlatformWebViewWidget {
  _TestWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
