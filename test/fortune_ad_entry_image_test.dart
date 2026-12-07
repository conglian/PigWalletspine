import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSBase/PSTbaBar.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAdEntry.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';

import 'fixtures/fortune_ad_images.dart';

void main() {
  const animatedColors = {0xff0000ff, 0x0000ffff};
  for (final (format, placement, tabIndex, fixture, expectedColors) in [
    (
      'GIF',
      PSFortunePlacement.homeIcon,
      0,
      fortuneAnimatedGifBase64,
      animatedColors,
    ),
    (
      'WebP',
      PSFortunePlacement.quizIcon,
      1,
      fortuneAnimatedWebpBase64,
      animatedColors,
    ),
    (
      'JPEG',
      PSFortunePlacement.wheelIcon,
      PigTabController.wheelIndex,
      fortuneJpegBase64,
      {0x808080ff},
    ),
    ('PNG', PSFortunePlacement.homeIcon, 0, fortunePngBase64, {0xee516bff}),
  ]) {
    testWidgets('${placement.name} renders $format creative frames', (
      tester,
    ) async {
      final mediaClient = MockClient((_) async => http.Response('', 404));
      addTearDown(mediaClient.close);
      final ads = PSFortuneAds(mediaClient: mediaClient);
      final active =
          ads.creative(placement) as ValueNotifier<PSFortuneCreative?>;
      addTearDown(active.dispose);
      active.value = PSFortuneCreative(
        placement: placement,
        imageBytes: base64Decode(fixture),
        landingPage: Uri.parse('https://ads.example.test/landing'),
        title: '$format creative',
      );

      final previousTab = PigTabController.currentIndex.value;
      PigTabController.switchTo(tabIndex);
      addTearDown(() => PigTabController.switchTo(previousTab));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: PSFortuneAdEntry(
              placement: placement,
              tabIndex: tabIndex,
              size: const Size(47, 45),
              ads: ads,
            ),
          ),
        ),
      );

      final raw = find.descendant(
        of: find.byType(PSFortuneAdEntry),
        matching: find.byType(RawImage),
      );
      final colors = <int>{};
      for (
        var attempt = 0;
        attempt < 40 && colors.length < expectedColors.length;
        attempt++
      ) {
        // The engine decodes on a separate thread, outside the test clock.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 40));
        if (raw.evaluate().isEmpty) continue;
        final image = tester.renderObject<RenderImage>(raw).image;
        if (image == null) continue;
        final rgba = await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        colors.add(rgba!.getUint32(0));
      }
      expect(colors, expectedColors);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'placements report their first impression without querying on visibility',
    (tester) async {
      final partnerImpressions = <String>[];
      final ads = _RecordingFortuneAds(
        mediaClient: MockClient((request) async {
          partnerImpressions.add(request.url.path);
          return http.Response('', 200);
        }),
      );
      addTearDown(ads.dispose);
      final previousTab = PigTabController.currentIndex.value;
      addTearDown(() => PigTabController.switchTo(previousTab));
      final previousSink = psFortuneAnalyticsSink;
      addTearDown(() => psFortuneAnalyticsSink = previousSink);
      final impressions = <Object?>[];
      psFortuneAnalyticsSink = (event, fields) {
        if (event == 'fa_impression') impressions.add(fields['page']);
      };
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final navigator = GlobalKey<NavigatorState>();
      final wheelScroll = ScrollController();
      addTearDown(wheelScroll.dispose);
      const placements = [
        PSFortunePlacement.quizIcon,
        PSFortunePlacement.wheelIcon,
      ];
      for (final placement in placements) {
        final active =
            ads.creative(placement) as ValueNotifier<PSFortuneCreative?>;
        active.value = PSFortuneCreative(
          placement: placement,
          imageBytes: base64Decode(fortunePngBase64),
          landingPage: Uri.parse('https://ads.example.test/landing'),
          impressionUrl: Uri.parse(
            'https://ads.example.test/${placement.name}',
          ),
          title: placement.name,
        );
      }
      Widget entry(PSFortunePlacement placement, int index) => Center(
        child: PSFortuneAdEntry(
          placement: placement,
          tabIndex: index,
          size: const Size(47, 45),
          ads: ads,
        ),
      );

      Future<void> showTab(int index) async {
        PigTabController.switchTo(index);
        // Let the scheduled visibility check run before asynchronous decoding.
        await tester.pump();
        for (var attempt = 0; attempt < 20; attempt++) {
          if (find.byType(RawImage).evaluate().isNotEmpty) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.byType(RawImage), findsOneWidget);
        await tester.pump();
      }

      PigTabController.switchTo(1);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: ValueListenableBuilder<int>(
            valueListenable: PigTabController.currentIndex,
            builder: (context, index, child) => IndexedStack(
              index: index,
              children: [
                const SizedBox.shrink(),
                entry(PSFortunePlacement.quizIcon, 1),
                SingleChildScrollView(
                  controller: wheelScroll,
                  child: Column(
                    children: [
                      entry(
                        PSFortunePlacement.wheelIcon,
                        PigTabController.wheelIndex,
                      ),
                      const SizedBox(height: 1000),
                    ],
                  ),
                ),
                const Text('Cash page'),
              ],
            ),
          ),
        ),
      );
      await showTab(1);
      await showTab(PigTabController.wheelIndex);
      expect(impressions, ['quiz', 'wheel']);
      expect(partnerImpressions, ['/quizIcon', '/wheelIcon']);
      expect(ads.verified, isEmpty);

      wheelScroll.jumpTo(150);
      await tester.pumpAndSettle();
      wheelScroll.jumpTo(0);
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Covering page')),
        ),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();

      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Ad landing')),
        ),
      );
      await tester.pumpAndSettle();
      final replacement = PSFortuneCreative(
        placement: PSFortunePlacement.wheelIcon,
        imageBytes: base64Decode(fortunePngBase64),
        landingPage: Uri.parse('https://ads.example.test/new-landing'),
        impressionUrl: Uri.parse('https://ads.example.test/new-wheel'),
        title: 'Refreshed wheel advert',
      );
      final wheel =
          ads.creative(PSFortunePlacement.wheelIcon)
              as ValueNotifier<PSFortuneCreative?>;
      wheel.value = replacement;
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await showTab(PigTabController.wheelIndex);
      expect(find.byKey(ObjectKey(replacement)), findsOneWidget);
      expect(impressions, ['quiz', 'wheel']);
      expect(partnerImpressions, ['/quizIcon', '/wheelIcon']);

      PigTabController.switchTo(PigTabController.cashIndex);
      await tester.pump();
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Ad landing')),
        ),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(impressions, ['quiz', 'wheel']);

      await showTab(1);
      await showTab(PigTabController.wheelIndex);
      expect(impressions, ['quiz', 'wheel']);
      expect(partnerImpressions, ['/quizIcon', '/wheelIcon']);
      expect(ads.verified, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _RecordingFortuneAds extends PSFortuneAds {
  _RecordingFortuneAds({super.mediaClient});

  final verified = <PSFortuneCreative>[];

  @override
  Future<void> verifyCreativeImpression(
    PSFortuneCreative creative, {
    int? rewardStage,
    double? rewardAmount,
    String? rewardConfigKey,
    bool fromPopup = false,
  }) async => verified.add(creative);
}
