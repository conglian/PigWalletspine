import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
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
