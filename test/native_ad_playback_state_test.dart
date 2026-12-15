import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
  testWidgets(
    'reports numeric TopOn experiment IDs from the display callback',
    (tester) async {
      final ads = await NativeAdTestHarness.mount(
        tester,
        topOnInterstitial: true,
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
        {'topon_SegmentId': '0', 'topon_ABTestId': '48'},
      ]);
      await ads.emitTopOnInterstitial('interstitialAdDidClose');
      expect(request.closeResults, [true]);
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
    await ads.emit('OnInterstitialLoadedEvent', interstitialId, revenue: 0.2);
    await ads.emit('OnRewardedLoadedEvent', rewardedId, revenue: 0.1);
    ads.readyByMethod['isInterstitialReady'] = false;

    final fallback = ads.show('fallback_rv');
    await tester.pump();
    expect(ads.readinessChecks, ['isInterstitialReady', 'isRewardedReady']);
    expect(ads.shows, ['showRewarded']);
    expect(ads.loads.where((load) => load == 'loadInterstitial'), hasLength(2));
    await ads.emit('OnRewardedDisplayedEvent', rewardedId);
    await ads.emit('OnRewardedHiddenEvent', rewardedId);
    expect(fallback.closeResults, [true]);
  });

  testWidgets('allows native display to settle after an overlap failure', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final attempt = ads.show('overlap_int');
    await tester.pump();
    await ads.emit(
      'OnInterstitialDisplayFailedEvent',
      interstitialId,
      error: '4006 / ALREADY_SHOWING',
    );
    expect(attempt.closeResults, [false]);
    expect(ads.manager.canAutoShowOnResume, isFalse);

    final retry = ads.show('after_overlap_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);
    await tester.pump(const Duration(seconds: 1));
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('OnRewardedDisplayFailedEvent', rewardedId);
    expect(retry.closeResults, [false]);
  });

  testWidgets('sends CloudX tags before both ad loads and clears old tags', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    ads.adCommands.clear();
    await ads.configure(groupIds: ['A', 'B']);
    expect(ads.adCommands.map((call) => call.method), [
      'setInterstitialExtraParameter',
      'setRewardedExtraParameter',
      'loadInterstitial',
      'loadRewarded',
    ]);
    expect(ads.adCommands.take(2).map((call) => call.arguments['key']), [
      'tags',
      'tags',
    ]);
    expect(ads.adCommands.take(2).map((call) => call.arguments['value']), [
      ['A', 'B'],
      ['A', 'B'],
    ]);
    await ads.emit('OnInterstitialLoadedEvent', interstitialId);
    await ads.emit('OnRewardedLoadedEvent', rewardedId);
    ads.adCommands.clear();

    await ads.configure();
    expect(ads.adCommands.take(2).map((call) => call.arguments['value']), [
      null,
      null,
    ]);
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
    await ads.emit('OnInterstitialDisplayedEvent', interstitialId);

    final whilePlaying = ads.show('playing_rv');
    await tester.pump();
    expect(whilePlaying.cacheResponses, [false]);
    expect(whilePlaying.closeResults, isEmpty);
    expect(ads.shows, ['showInterstitial']);

    await ads.emit('OnInterstitialHiddenEvent', interstitialId);
    expect(interstitial.closeResults, [true]);
    expect(duplicate.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isFalse);
  });

  testWidgets('ignores another ad close and releases on display failure', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);

    final interstitial = ads.show('target_int');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);

    await ads.emit('OnRewardedHiddenEvent', rewardedId);
    expect(interstitial.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('OnInterstitialDisplayFailedEvent', interstitialId);
    expect(interstitial.closeResults, [false]);
    expect(ads.manager.is_showAd, isFalse);

    final rewarded = ads.show('next_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showRewarded']);
    await ads.emit('OnRewardedHiddenEvent', rewardedId);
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

    await tester.pump(const Duration(seconds: 5));
    expect(ads.manager.is_showAd, isTrue);
    expect(interstitial.closeResults, isEmpty);

    await tester.pump(const Duration(minutes: 3));
    expect(ads.manager.is_showAd, isFalse);
    expect(interstitial.closeResults, [false]);

    final rewarded = ads.show('after_timeout_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showRewarded']);

    await ads.emit('OnInterstitialHiddenEvent', interstitialId);
    expect(interstitial.closeResults, [false]);
    expect(rewarded.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('OnRewardedDisplayFailedEvent', rewardedId);
    expect(rewarded.closeResults, [false]);
  });

  testWidgets('suspends the displayed ad timeout while backgrounded', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);

    final interstitial = ads.show('suspended_int');
    await tester.pump();
    expect(ads.shows, ['showInterstitial']);
    await ads.emit('OnInterstitialDisplayedEvent', interstitialId);

    await ads.moveTo(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 3));
    expect(ads.manager.is_showAd, isTrue);
    expect(interstitial.closeResults, isEmpty);

    await ads.moveTo(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(ads.manager.is_showAd, isTrue);
    expect(interstitial.closeResults, isEmpty);

    await tester.pump(const Duration(minutes: 3));
    expect(ads.manager.is_showAd, isFalse);
    expect(interstitial.closeResults, [false]);
    await ads.emit('OnInterstitialHiddenEvent', interstitialId);
  });

  testWidgets('ignores a timed out close before the reused unit displays', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(tester);
    final timedOut = ads.show('first_int');
    await tester.pump();
    await ads.emit('OnInterstitialDisplayedEvent', interstitialId);
    await tester.pump(const Duration(minutes: 3));
    expect(timedOut.closeResults, [false]);

    await ads.emit('OnInterstitialLoadedEvent', interstitialId);
    final next = ads.show('second_int');
    await tester.pump();
    expect(ads.shows, ['showInterstitial', 'showInterstitial']);

    await ads.emit('OnInterstitialHiddenEvent', interstitialId);
    expect(timedOut.closeResults, [false]);
    expect(next.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emit('OnInterstitialDisplayedEvent', interstitialId);
    await ads.emit('OnInterstitialHiddenEvent', interstitialId);
    expect(next.closeResults, [true]);
    expect(ads.manager.is_showAd, isFalse);
  });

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

    await ads.emit('OnRewardedDisplayFailedEvent', rewardedId);
    expect(next.closeResults, [false]);
  });
}
