import 'package:flutter_test/flutter_test.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
  testWidgets('backs off terminal load failures independently per ad unit', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      topOnInterstitial: true,
      deliverInitialLoadCallbacks: false,
    );
    int topOnLoads() =>
        ads.loads.where((ad) => ad == 'loadInterstitialAd').length;
    int cloudXLoads() => ads.loads.where((ad) => ad == 'loadRewarded').length;

    await ads.emitTopOnInterstitial('interstitialAdDidAdSourceLoadFail');
    await ads.configure(topOnInterstitial: true);
    await tester.pump(const Duration(seconds: 5));
    expect(topOnLoads(), 1);
    expect(cloudXLoads(), 1);

    await ads.emit('OnRewardedLoadFailedEvent', rewardedId);
    await ads.emit('OnRewardedLoadFailedEvent', rewardedId);
    await tester.pump(const Duration(seconds: 3));
    expect(cloudXLoads(), 1);
    await tester.pump(const Duration(seconds: 1));
    expect(cloudXLoads(), 2);
    await ads.emit('OnRewardedLoadedEvent', rewardedId);
    expect(topOnLoads(), 1);

    final reward = ads.show('reload_rv');
    await tester.pump();
    await ads.emit('OnRewardedDisplayedEvent', rewardedId);
    await ads.emit('OnRewardedHiddenEvent', rewardedId);
    expect(reward.closeResults, [true]);
    expect(cloudXLoads(), 3);
    await ads.emit('OnRewardedLoadFailedEvent', rewardedId);
    await tester.pump(const Duration(seconds: 3));
    expect(cloudXLoads(), 3);
    await tester.pump(const Duration(seconds: 1));
    expect(cloudXLoads(), 4);
    await ads.emit('OnRewardedLoadedEvent', rewardedId);

    var topOnRequests = 1;
    for (final seconds in [4, 8, 16, 32, 64, 64]) {
      await ads.emitTopOnInterstitial('interstitialAdFailToLoadAD');
      await ads.emitTopOnInterstitial('interstitialAdFailToLoadAD');
      await tester.pump(Duration(seconds: seconds - 1));
      expect(topOnLoads(), topOnRequests);
      await tester.pump(const Duration(seconds: 1));
      expect(topOnLoads(), ++topOnRequests);
    }
    expect(cloudXLoads(), 4);

    await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
    await ads.configure(topOnInterstitial: true);
    expect(topOnLoads(), ++topOnRequests);
    expect(cloudXLoads(), 5);

    await ads.emitTopOnInterstitial('interstitialAdFailToLoadAD');
    await ads.emit('OnRewardedLoadFailedEvent', rewardedId);
    await tester.pump(const Duration(seconds: 3));
    expect(topOnLoads(), topOnRequests);
    expect(cloudXLoads(), 5);
    await ads.emit('OnRewardedLoadedEvent', rewardedId);
    await tester.pump(const Duration(seconds: 1));
    expect(topOnLoads(), ++topOnRequests);
    expect(cloudXLoads(), 5);
    await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
  });
}
