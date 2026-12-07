import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSBase/PSTbaBar.dart';
import 'package:piggywalletspinearn/PSDialog/PSDialog.dart';
import 'package:piggywalletspinearn/PSPigVC/PSPigWheel.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAdEntry.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/fortune_ad_images.dart';
import 'widget_test.dart' show host;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await PSLocale.initialize(const Locale('en', 'US'));
    await PSNumberHelpers().initNumberModel();
  });

  for (final (currency, level) in [('cash', 0), ('diamonds', 1), ('gold', 2)]) {
    testWidgets('the reward banner captures the $currency stage', (
      tester,
    ) async {
      await http.runWithClient(
        () => _testCapturedBannerReward(tester, level: level),
        () => MockClient((_) async => http.Response('{}', 200)),
      );
    });
  }

  testWidgets(
    'the wheel retains its interactive icon without the bottom banner',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      await PSLocalProvider.instance.init();
      final previousTab = PigTabController.currentIndex.value;
      PigTabController.switchTo(PigTabController.wheelIndex);
      addTearDown(() => PigTabController.switchTo(previousTab));
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const atlas = 'assets/spine/shouzhi/skeleton.atlas';
      final deferredAtlas = Completer<ByteData?>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      rootBundle.evict(atlas);
      messenger.setMockMessageHandler('flutter/assets', (message) {
        if (const StringCodec().decodeMessage(message) == atlas) {
          return deferredAtlas.future;
        }
        return messenger.delegate.send('flutter/assets', message);
      });
      addTearDown(() {
        messenger.setMockMessageHandler('flutter/assets', null);
        rootBundle.evict(atlas);
      });

      const placement = PSFortunePlacement.wheelIcon;
      final active =
          PSFortuneAds.instance.creative(placement)
              as ValueNotifier<PSFortuneCreative?>;
      final previous = active.value;
      active.value = null;
      addTearDown(() => active.value = previous);
      const tabBar = Key('wheel-test-tab-bar');
      await tester.pumpWidget(
        host(
          const Scaffold(
            body: PSPigWheel(),
            bottomNavigationBar: SizedBox(key: tabBar, height: 81),
          ),
        ),
      );
      final entry = find.byWidgetPredicate(
        (widget) => widget is PSFortuneAdEntry && widget.placement == placement,
      );
      final bottomBanner = find.byWidgetPredicate(
        (widget) =>
            widget is PSFortuneAdEntry &&
            widget.placement == PSFortunePlacement.wheelBanner,
      );
      expect(entry, findsOneWidget);
      expect(bottomBanner, findsNothing);

      final image = base64Decode(fortunePngBase64);
      final context = tester.element(entry);
      final width = tester.widget<PSFortuneAdEntry>(entry).size.width;
      final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context))
          .ceil();
      await tester.runAsync(
        () => precacheImage(
          ResizeImage(MemoryImage(image), width: cacheWidth),
          context,
        ),
      );
      active.value = PSFortuneCreative(
        placement: placement,
        imageBytes: image,
        landingPage: Uri.parse('https://ads.example.test/wheel'),
        title: 'Wheel offer',
      );
      await tester.pump();
      await tester.pump();

      final icon = find.descendant(of: entry, matching: find.byType(RawImage));
      expect(icon.hitTestable(), findsOneWidget);
      expect(bottomBanner, findsNothing);
      expect(
        tester.getRect(icon).bottom,
        lessThan(tester.getRect(find.byKey(tabBar)).top),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<void> _testCapturedBannerReward(
  WidgetTester tester, {
  required int level,
}) async {
  const initialCash = 2.0;
  const initialProgress = 1.0;
  const award = 1.5;
  final provider = PSLocalProvider.instance;
  final cashKey = provider.ps_dolas_numberName;
  final oldCashKey = provider.ps_dolas_old_numberName;
  final isCash = level == 0;
  SharedPreferences.setMockInitialValues({
    cashKey: initialCash,
    oldCashKey: initialCash,
    provider.ps_pig_level_indexName: initialProgress,
    provider.ps_pig_levelName: level,
    if (isCash) PSLocalProvider.cashRewardBannerSeenKey: true,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  await provider.init();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const deviceInfo = MethodChannel('flutter_tba_info');
  messenger.setMockMethodCallHandler(deviceInfo, (_) async => 'test');
  addTearDown(() => messenger.setMockMethodCallHandler(deviceInfo, null));

  final rewardDialog = isCash
      ? const PSPopAwardToolDialog(type: .quiz, isGuide: false, award: award)
      : PSPopWheelAwaradDialog(
          type: .wheel,
          is_wheel: false,
          is_rv: false,
          award: award,
        );
  await tester.pumpWidget(
    host(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => isCash
                ? context.tipShow(rewardDialog)
                : context.tipShowAdvanced(rewardDialog),
            child: const Text('Open reward'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open reward'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();

  final entry = tester.widget<PSFortuneAdEntry>(find.byType(PSFortuneAdEntry));
  expect(entry.rewardStage, level);
  expect(provider.ps_dolas_number, initialCash);
  expect(provider.ps_pig_level_index, initialProgress);

  await tester.pumpWidget(const SizedBox.shrink());
}
