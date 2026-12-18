import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_ad_manger.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
  testWidgets('uncached app ads cannot report a successful close', (
    tester,
  ) async {
    final harness = await NativeAdTestHarness.mount(tester);
    final ads = PSPigAds();
    expect(ads.skipAd, isFalse);
    for (final placement in ['nskdh_launch', 'test_rv']) {
      final cacheResponses = <bool>[];
      ads.ps_showAd(
        harness.context,
        placement,
        showDialog: false,
        onCacheResponse: cacheResponses.add,
        adDidClosed: (_) => fail('No SDK ad was shown'),
      );
      await tester.pump();
      expect(cacheResponses, [false]);
      expect(ads.is_showAd, isFalse);
    }
  });

  testWidgets(
    'updates only the Android experiment property for the displayed format',
    (tester) async {
      final ads = await NativeAdTestHarness.mount(
        tester,
        topOnInterstitial: true,
        topOnRewarded: true,
      );
      const channel = MethodChannel(
        'com.piggywallet.spinfun.pro/user_properties',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final properties = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        properties.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
      final request = ads.show('topon_group_int');
      await tester.pump();
      expect(ads.shows, ['showInterstitialAd']);

      await ads.emitTopOnInterstitial(
        'interstitialDidShowSucceed',
        extras: {'segment_id': 0, 'abtest_id': 48},
      );
      expect(properties, [
        {'topon_SegmentId': '0', 'topon_ABTestId_int': '48'},
      ]);
      await ads.emitTopOnInterstitial('interstitialAdDidClose');
      expect(request.closeResults, [true]);

      await tester.pump(const Duration(milliseconds: 350));
      ads.show('topon_group_rv');
      await tester.pump();
      await ads.emitTopOnRewarded(
        'rewardedVideoDidStartPlaying',
        extras: {'abtest_id': 'exp-R'},
      );
      expect(properties, [
        {'topon_SegmentId': '0', 'topon_ABTestId_int': '48'},
        {'topon_ABTestId_rv': 'exp-R'},
      ]);
      await ads.emitTopOnRewarded('rewardedVideoDidClose');
    },
  );

  testWidgets('tries another cached unit if first candidate is stale', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      deliverInitialLoadCallbacks: false,
    );
    await ads.configure(compare: true);
    await ads.emit('loaded', interstitialId, revenue: 0.2);
    await ads.emit('loaded', rewardedId, revenue: 0.1);
    ads.readyByMethod['isInterstitialReady'] = false;

    final fallback = ads.show('fallback_rv');
    await tester.pump();
    expect(ads.readinessChecks, ['isInterstitialReady', 'isRewardedReady']);
    expect(ads.shows, ['showRewarded']);
    expect(ads.loads.where((load) => load == 'loadInterstitial'), hasLength(2));
    await ads.emit('displayed', rewardedId);
    await ads.emit('closed', rewardedId);
    expect(fallback.closeResults, [true]);
  });

  testWidgets('allows native display to settle after an overlap failure', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final attempt = ads.show('overlap_int');
    await tester.pump();
    await ads.emit(
      'displayFailed',
      interstitialId,
      errorCode: 4006,
      platformCode: 'ALREADY_SHOWING',
    );
    expect(attempt.closeResults, [false]);
    expect(ads.manager.canAutoShowOnResume, isFalse);

    final retry = ads.show('after_overlap_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);
    await tester.pump(const Duration(seconds: 1));
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('displayFailed', rewardedId);
    expect(retry.closeResults, [false]);
  });

  testWidgets('does not impose overlap cooldown on a CloudX 4006 TIMEOUT', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final attempt = ads.show('sdk_timeout_int');
    await tester.pump();
    await ads.emit(
      'displayFailed',
      interstitialId,
      error: 'Ad presentation timed out',
      errorCode: 4006,
      platformCode: 'TIMEOUT',
    );
    expect(attempt.closeResults, [false]);
    expect(ads.manager.canAutoShowOnResume, isTrue);

    final retry = ads.show('after_timeout_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('displayed', rewardedId);
    await ads.emit('closed', rewardedId);
    expect(retry.closeResults, [true]);
  });

  testWidgets('sends CloudX tags with both loads and clears old tags', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    ads.adCommands.clear();
    await ads.configure(groupIds: ['A', 'B']);
    expect(ads.adCommands.map((call) => call.method), ['load', 'load']);
    expect(ads.adCommands.map((call) => call.arguments['adUnitId']), [
      interstitialId,
      rewardedId,
    ]);
    expect(ads.adCommands.map((call) => call.arguments['rewarded']), [
      false,
      true,
    ]);
    expect(ads.adCommands.map((call) => call.arguments['tags']), [
      ['A', 'B'],
      ['A', 'B'],
    ]);
    await ads.emit('loaded', interstitialId);
    await ads.emit('loaded', rewardedId);
    ads.adCommands.clear();

    await ads.configure();
    expect(ads.adCommands.map((call) => call.method), ['load', 'load']);
    expect(
      ads.adCommands.map((call) => call.arguments['tags']),
      everyElement(anyOf(isNull, isEmpty)),
    );
  });

  testWidgets('rejects overlapping requests while preparing and playing', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final readiness = Completer<bool>();
    ads.readiness = readiness.future;

    final interstitial = ads.show('initial_int');
    await tester.pump();
    expect(ads.readinessChecks, ['isInterstitialReady']);
    expect(ads.shows, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    final duplicate = ads.show('initial_int');
    final whilePreparing = ads.show('preparing_rv');
    await tester.pump();
    expect(duplicate.cacheResponses, isEmpty);
    expect(duplicate.closeResults, isEmpty);
    expect(whilePreparing.cacheResponses, [false]);
    expect(whilePreparing.closeResults, isEmpty);
    expect(ads.readinessChecks, ['isInterstitialReady']);

    readiness.complete(true);
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);
    await ads.emit('displayed', interstitialId);

    final whilePlaying = ads.show('playing_rv');
    await tester.pump();
    expect(whilePlaying.cacheResponses, [false]);
    expect(whilePlaying.closeResults, isEmpty);
    expect(ads.shows, ['showInterstitial']);

    await ads.emit('closed', interstitialId);
    expect(interstitial.closeResults, [true]);
    expect(duplicate.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isFalse);
  });

  testWidgets('waits 350 ms after a close before dispatching another show', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final first = ads.show('first_int');
    await tester.pump();
    await ads.emit('displayed', interstitialId);
    await ads.emit('closed', interstitialId);
    expect(first.closeResults, [true]);

    await tester.pump(const Duration(milliseconds: 185));
    final next = ads.show('quick_followup_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);
    await tester.pump(const Duration(milliseconds: 164));
    expect(ads.shows, ['showInterstitial']);

    await tester.pump(const Duration(milliseconds: 1));
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('displayed', rewardedId);
    await ads.emit('closed', rewardedId);
    expect(next.closeResults, [true]);
  });

  testWidgets('ignores another ad close and releases on display failure', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);

    final interstitial = ads.show('target_int');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);

    await ads.emit(
      'closed',
      rewardedId,
      requestId: ads.requestIdFor(interstitialId),
    );
    expect(interstitial.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('displayFailed', interstitialId);
    expect(interstitial.closeResults, [false]);
    expect(ads.manager.is_showAd, isFalse);

    final rewarded = ads.show('next_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('closed', rewardedId);
    expect(rewarded.closeResults, [false]);
    expect(ads.manager.is_showAd, isFalse);
  });

  testWidgets('releases a missing terminal callback after the timeout', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);

    final interstitial = ads.show('missing_int');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);

    final showId = ads.requestIdFor(interstitialId);
    await tester.pump(const Duration(seconds: 29));
    expect(ads.manager.is_showAd, isTrue);
    expect(interstitial.closeResults, isEmpty);

    await tester.pump(const Duration(seconds: 1));
    expect(ads.manager.is_showAd, isFalse);
    expect(interstitial.closeResults, [false]);
    expect(ads.releases, [showId]);

    final rewarded = ads.show('after_timeout_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showRewarded']);

    await ads.emit('closed', interstitialId);
    expect(interstitial.closeResults, [false]);
    expect(rewarded.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('displayFailed', rewardedId);
    expect(rewarded.closeResults, [false]);
  });

  for (final (phase, timeout) in [
    ('display', const Duration(seconds: 30)),
    ('close', const Duration(minutes: 2)),
  ]) {
    testWidgets('preserves the $phase timeout across background switches', (
      tester,
    ) async {
      final ads = await NativeAdTestHarness.mount(tester);
      final attempt = ads.show('suspended_int');
      await tester.pump();
      if (phase == 'close') await ads.emit('displayed', interstitialId);
      final requestId = ads.requestIdFor(interstitialId);
      await tester.pump(timeout - const Duration(seconds: 8));

      await ads.moveTo(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 3));
      expect(attempt.closeResults, isEmpty);
      expect(ads.manager.canAutoShowOnResume, isFalse);

      await ads.moveTo(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      await ads.moveTo(AppLifecycleState.inactive);
      await tester.pump(const Duration(milliseconds: 100));
      await ads.moveTo(AppLifecycleState.resumed);
      expect(ads.manager.canAutoShowOnResume, isFalse);

      await tester.pump(const Duration(seconds: 4));
      expect(attempt.closeResults, isEmpty);
      expect(ads.manager.is_showAd, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(attempt.closeResults, [false]);
      expect(ads.manager.is_showAd, isFalse);
      expect(ads.releases, [requestId]);
    });
  }

  testWidgets(
    'ignores old CloudX callbacks after the same unit displays again',
    (tester) async {
      final ads = await NativeAdTestHarness.mount(tester);
      final timedOut = ads.show('first_int');
      await tester.pump();
      final firstId = ads.requestIdFor(interstitialId);
      await ads.emit('displayed', interstitialId);
      await tester.pump(const Duration(minutes: 2));
      expect(timedOut.closeResults, [false]);
      expect(ads.releases, [firstId]);

      await ads.emit('loaded', interstitialId);
      final next = ads.show('second_int');
      await tester.pump();
      expect(ads.shows, ['showInterstitial', 'showInterstitial']);
      final secondId = ads.requestIdFor(interstitialId);
      expect(secondId, isNot(firstId));
      await ads.emit('displayed', interstitialId);

      await ads.emit('closed', interstitialId, requestId: firstId);
      await ads.emit('displayFailed', interstitialId, requestId: firstId);
      await ads.emit('closed', interstitialId, includeRequestId: false);
      expect(next.closeResults, isEmpty);
      expect(ads.manager.is_showAd, isTrue);
      expect(ads.releases, [firstId]);

      await ads.emit('closed', interstitialId);
      expect(timedOut.closeResults, [false]);
      expect(next.closeResults, [true]);
      expect(ads.manager.is_showAd, isFalse);
      expect(ads.releases, [firstId, secondId]);
    },
  );

  testWidgets('discards SDK readiness returned after the request times out', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final readiness = Completer<bool>();
    ads.readiness = readiness.future;
    final first = ads.show('readiness_timeout_int');
    await tester.pump();
    expect(ads.shows, isEmpty);

    await tester.pump(const Duration(seconds: 15));
    expect(first.cacheResponses, [false]);
    expect(first.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isFalse);

    ads.readiness = null;
    final next = ads.show('ready_rv');
    await tester.pump();
    readiness.complete(true);
    await tester.pump();
    expect(ads.shows, ['showRewarded']);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('displayFailed', rewardedId);
    expect(next.closeResults, [false]);
  });
}
