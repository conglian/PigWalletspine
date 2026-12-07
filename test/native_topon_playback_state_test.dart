import 'package:flutter_test/flutter_test.dart';

import 'fixtures/native_ad_test_harness.dart';

void main() {
  testWidgets('releases on TopOn interstitial show and play errors', (
    tester,
  ) async {
    final ads = await NativeAdTestHarness.mount(
      tester,
      topOnInterstitial: true,
    );

    for (final failure in [
      'interstitialFailedToShow',
      'interstitialDidFailToPlayVideo',
    ]) {
      await ads.emitTopOnInterstitial('interstitialAdDidFinishLoading');
      final interstitial = ads.show('topon_int');
      await tester.pump();
      expect(ads.shows.last, 'showInterstitialAd');
      expect(ads.manager.is_showAd, isTrue);

      await ads.emitTopOnInterstitial(failure);
      expect(interstitial.closeResults, [false]);
      expect(ads.manager.is_showAd, isFalse);
    }
    expect(ads.shows, ['showInterstitialAd', 'showInterstitialAd']);
  });
}
