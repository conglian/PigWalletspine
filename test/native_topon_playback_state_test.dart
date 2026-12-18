import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/PSTBAEventTool.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
  Future<List<Object?>> captureUserEvents(
    WidgetTester tester,
    Future<void> Function(NativeAdTestHarness) exercise,
  ) async {
    final events = <Object?>[];
    await http.runWithClient(
      () async {
        final ads = await NativeAdTestHarness.mount(
          tester,
          topOnInterstitial: true,
          topOnRewarded: true,
        );
        PSRequestHelpers.tba_event_Url = 'https://example.invalid/tba';
        await exercise(ads);
      },
      () => MockClient((request) async {
        final body = jsonDecode(request.body);
        if (body['infima'] == 'crewel') events.add(body['hermetic']);
        return http.Response('', 200);
      }),
    );
    return events;
  }

  testWidgets('posts both TopOn IDs once for the matching interstitial', (
    tester,
  ) async {
    final events = await captureUserEvents(tester, (ads) async {
      await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
      ads.show('topon_int');
      await tester.pump();
      await ads.emitTopOnInterstitial(
        'interstitialDidShowSucceed',
        requestId: 'previous-show',
        extras: {'segment_id': 999, 'abtest_id': 'stale'},
      );
      for (var i = 0; i < 2; i++) {
        await ads.emitTopOnInterstitial(
          'interstitialDidShowSucceed',
          extras: {'segment_id': 0, 'abtest_id': 48},
        );
      }
      await ads.emitTopOnInterstitial('interstitialAdDidClose');
    });
    expect(
      events,
      unorderedEquals([
        {'topon_SegmentId': '0'},
        {'topon_ABTestId_int': '48'},
      ]),
    );
  });

  testWidgets('posts a string AB ID without a segment on rewarded start', (
    tester,
  ) async {
    final events = await captureUserEvents(tester, (ads) async {
      ads.show('topon_rv');
      await tester.pump();
      await ads.emitTopOnRewarded(
        'rewardedVideoDidStartPlaying',
        extras: {'abtest_id': 'exp-A'},
      );
      await ads.emitTopOnRewarded('rewardedVideoDidClose');
    });
    expect(events, [
      {'topon_ABTestId_rv': 'exp-A'},
    ]);
  });

  testWidgets(
    'reports the actual TopOn format when a reward entry shows an interstitial',
    (tester) async {
      final events = await captureUserEvents(tester, (ads) async {
        await ads.configure(
          topOnInterstitial: true,
          topOnRewarded: true,
          compare: true,
        );
        await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
        ads.show('compare_rv');
        await tester.pump();
        expect(ads.shows, ['showInterstitialAd']);
        await ads.emitTopOnInterstitial(
          'interstitialDidShowSucceed',
          extras: {'abtest_id': 'int-A'},
        );
        await ads.emitTopOnInterstitial('interstitialAdDidClose');
        await tester.pump(const Duration(milliseconds: 350));

        await ads.emitTopOnRewarded('rewardedVideoDidFinishLoading');
        ads.show('compare_rv');
        await tester.pump();
        expect(ads.shows, ['showInterstitialAd', 'showRewardedVideo']);
        await ads.emitTopOnRewarded(
          'rewardedVideoDidStartPlaying',
          extras: {'abtest_id': 0},
        );
        await ads.emitTopOnRewarded('rewardedVideoDidClose');
      });
      expect(events, [
        {'topon_ABTestId_int': 'int-A'},
        {'topon_ABTestId_rv': '0'},
      ]);
    },
  );

  testWidgets('skips an empty TopOn AB ID and still posts the segment', (
    tester,
  ) async {
    final events = await captureUserEvents(tester, (ads) async {
      ads.show('topon_rv');
      await tester.pump();
      await ads.emitTopOnRewarded(
        'rewardedVideoDidStartPlaying',
        extras: {'segment_id': 9, 'abtest_id': ''},
      );
      await ads.emitTopOnRewarded('rewardedVideoDidClose');
    });
    expect(events, [
      {'topon_SegmentId': '9'},
    ]);
  });

  testWidgets('releases on TopOn interstitial show and play errors', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      topOnInterstitial: true,
    );

    for (final (failure, message) in [
      ('interstitialFailedToShow', 'Test TopOn show failure'),
      (
        'interstitialDidFailToPlayVideo',
        'code: [4006], platformCode: [TIMEOUT]',
      ),
    ]) {
      await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
      final interstitial = ads.show('topon_int');
      await tester.pump();
      expect(ads.shows.last, 'showInterstitialAd');
      expect(ads.manager.is_showAd, isTrue);

      await ads.emitTopOnInterstitial(failure, message: message);
      expect(interstitial.closeResults, [false]);
      expect(ads.manager.is_showAd, isFalse);
      expect(ads.manager.canAutoShowOnResume, isTrue);
    }
    expect(ads.shows, ['showInterstitialAd', 'showInterstitialAd']);
  });

  testWidgets('ignores an old TopOn close and failure after the next display', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      topOnInterstitial: true,
    );
    await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
    final first = ads.show('first_topon_int');
    await tester.pump();
    final firstId = ads.requestIdFor(interstitialId);
    await ads.emitTopOnInterstitial('interstitialDidShowSucceed');
    await tester.pump(const Duration(minutes: 2));
    expect(first.closeResults, [false]);

    await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
    final retry = ads.show('next_topon_int');
    await tester.pump();
    expect(ads.requestIdFor(interstitialId), isNot(firstId));
    await ads.emitTopOnInterstitial('interstitialDidShowSucceed');

    await ads.emitTopOnInterstitial(
      'interstitialAdDidClose',
      requestId: firstId,
    );
    await ads.emitTopOnInterstitial(
      'interstitialDidFailToPlayVideo',
      requestId: firstId,
    );
    await ads.emitTopOnInterstitial(
      'interstitialAdDidClose',
      includeRequestId: false,
    );
    expect(retry.closeResults, isEmpty);
    expect(ads.manager.is_showAd, isTrue);

    await ads.emitTopOnInterstitial('interstitialAdDidClose');
    expect(first.closeResults, [false]);
    expect(retry.closeResults, [true]);
    expect(ads.manager.is_showAd, isFalse);
  });

  testWidgets('uses the overlap cooldown for TopOn Unity Ads 52201', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      topOnInterstitial: true,
    );
    await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
    final first = ads.show('unity_overlap_int');
    await tester.pump();
    await ads.emitTopOnInterstitial(
      'interstitialDidFailToPlayVideo',
      message: 'Unity Ads 52201. An ad is already being shown.',
    );
    expect(first.closeResults, [false]);
    expect(ads.manager.canAutoShowOnResume, isFalse);

    final retry = ads.show('after_unity_rv');
    await tester.pump();
    expect(ads.shows, ['showInterstitialAd']);
    await tester.pump(const Duration(seconds: 1));
    expect(ads.shows, ['showInterstitialAd', 'showRewarded']);
    await ads.emit('displayed', rewardedId);
    await ads.emit('closed', rewardedId);
    expect(retry.closeResults, [true]);
  });

  testWidgets('accepts matching TopOn rewarded callbacks once', (tester) async {
    final ads = await NativeAdTestHarness.mount(tester, topOnRewarded: true);
    final rewarded = ads.show('normal_topon_rv');
    await tester.pump();
    expect(ads.shows, ['showRewardedVideo']);
    await ads.emitTopOnRewarded('rewardedVideoDidStartPlaying');
    await ads.emitTopOnRewarded('rewardedVideoDidClose');
    await ads.emitTopOnRewarded('rewardedVideoDidClose');
    expect(rewarded.closeResults, [true]);
    expect(ads.manager.is_showAd, isFalse);
  });
}
