import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSBase/PSTbaBar.dart';
import 'package:piggywalletspinearn/PSDialog/PSDialog.dart';
import 'package:piggywalletspinearn/PSDialog/PSGuideDialog.dart';
import 'package:piggywalletspinearn/PSDialog/PSGuideManager.dart';
import 'package:piggywalletspinearn/PSTool/PSInAppNotification.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import 'package:piggywalletspinearn/PSTool/ps_stroke_text.dart';
import 'package:piggywalletspinearn/PSTool/ps_text.dart';
import 'package:piggywalletspinearn/main.dart' show trigger;
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' show host;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await PSLocale.initialize(const Locale('en', 'US'));
    await PSNumberHelpers().initNumberModel();
  });

  testWidgets(
    'three guide answers lead to mandatory payout confirmation',
    (tester) => http.runWithClient(() async {
      final prefs = await _prepare(tester, step: 7);
      await tester.pumpWidget(_launchGuide(warm: true));
      await tester.tap(find.text('Open guide'));
      await tester.pumpAndSettle();

      const questions = [
        ('Who gives you money here?', 'Advertisers'),
        ('When can you withdraw your cash?', 'When you get a Golden Pig'),
        ('What’s the fastest way to fill your PiggyBoost?', 'Watch more ads'),
      ];
      final guideQuiz = find.byType(PSGuideNew8Dialog, skipOffstage: false);
      for (final (question, answer) in questions) {
        expect(_strokeText(question), findsOneWidget);
        await tester.tap(_strokeButton(answer));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        final reward = find.byType(PSPopAwardToolDialog);
        expect(reward, findsOneWidget);
        expect(tester.widget<PSPopAwardToolDialog>(reward).isGuide, isTrue);
        await tester.tap(
          find.descendant(of: reward, matching: _gameText('Claim')),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }

      expect(guideQuiz, findsNothing);
      expect(find.byType(PSGuideNew9Dialog), findsOneWidget);
      expect(_gameText('Quiz passed'), findsOneWidget);
      expect(prefs.getInt('guide_step'), 8);
      expect(
        PSLocalProvider.instance.ps_dolas_number,
        3 * PSNumberHelpers().intModel!.firstAdPrize,
      );

      await tester.tap(_strokeButton('Confirm Now'));
      await tester.pumpAndSettle();
      await _expectMandatoryForm(tester, prefs);

      const account = 'guide-test@example.com';
      await tester.enterText(find.byType(TextField), account);
      await tester.pump();
      final submit = find.widgetWithText(FilledButton, PSLocale.tr('Confirm'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.byType(PSGuideNew10Dialog, skipOffstage: false),
        findsNothing,
      );
      expect(find.byType(PSGuideNew11Dialog), findsOneWidget);
      expect(prefs.getInt('guide_step'), 10);
      expect(
        prefs.getString(PSLocalProvider.instance.ps_account_idName),
        account,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response('{}', 200))),
  );

  testWidgets(
    'cold start resumes the locked payout confirmation route',
    (tester) => http.runWithClient(() async {
      final prefs = await _prepare(tester, step: 9);
      expect(homeKey.currentContext, isNull);
      await tester.pumpWidget(_launchGuide(warm: false));
      await tester.tap(find.text('Open guide'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byType(PigBottomExample, skipOffstage: false),
        findsOneWidget,
      );
      await _expectMandatoryForm(tester, prefs);
      expect(tester.takeException(), isNull);

      PSInAppNotification().dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    }, () => MockClient((_) async => http.Response('{}', 200))),
  );
}

Widget _launchGuide({required bool warm}) => host(
  Builder(
    key: warm ? homeKey : null,
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => PSGuideManager.showStep(context),
          child: const Text('Open guide'),
        ),
      ),
    ),
  ),
);

Finder _strokeText(String label) => find.byWidgetPredicate(
  (widget) => widget is PSStrokeText && widget.text == PSLocale.tr(label),
);

Finder _strokeButton(String label) => find.ancestor(
  of: _strokeText(label),
  matching: find.byType(ParticleButton),
);

Finder _gameText(String label) => find.byWidgetPredicate(
  (widget) => widget is PSText && widget.text == PSLocale.tr(label),
);

Future<void> _expectMandatoryForm(
  WidgetTester tester,
  SharedPreferences prefs,
) async {
  final form = find.byType(PSGuideNew10Dialog);
  expect(form, findsOneWidget);
  expect(prefs.getInt('guide_step'), 9);
  expect(find.byTooltip('Close'), findsNothing);
  expect(find.byIcon(Icons.close), findsNothing);
  await tester.binding.handlePopRoute();
  await tester.pump(const Duration(milliseconds: 350));
  expect(form, findsOneWidget);
  expect(prefs.getInt('guide_step'), 9);
}

Future<SharedPreferences> _prepare(
  WidgetTester tester, {
  required int step,
}) async {
  SharedPreferences.setMockInitialValues({
    'guide_step': step,
    'guide_version': PSGuideManager.currentVersion,
  });
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const device = MethodChannel('flutter_tba_info');
  const risk = MethodChannel('pigwalletspineFK');
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const lifecycle = MethodChannel('flutter_lifecycle_detector');
  messenger.setMockMethodCallHandler(device, (_) async => 'test');
  messenger.setMockMethodCallHandler(
    risk,
    (call) async => switch (call.method) {
      'getNumberUnitID' || 'installer' => '',
      _ => false,
    },
  );
  messenger.setMockMethodCallHandler(
    notifications,
    (call) async => switch (call.method) {
      'initialize' ||
      'areNotificationsEnabled' ||
      'requestNotificationsPermission' => true,
      'extractMessageReceivedNum' => 0,
      _ => null,
    },
  );
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  messenger.setMockMethodCallHandler(lifecycle, (_) async => null);

  final atlasLoad = Completer<ByteData?>();
  final intercepted = <String>{};
  messenger.setMockMessageHandler('flutter/assets', (message) {
    final path = const StringCodec().decodeMessage(message);
    if (path != null &&
        path.startsWith('assets/spine/') &&
        path.endsWith('.atlas')) {
      intercepted.add(path);
      return atlasLoad.future;
    }
    return messenger.delegate.send('flutter/assets', message);
  });
  addTearDown(() {
    for (final channel in [device, risk, notifications, lifecycle]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    messenger.setMockMessageHandler('flutter/assets', null);
    for (final path in intercepted) {
      rootBundle.evict(path);
    }
  });

  await PSLocalProvider.instance.init();
  await trigger.init();
  return SharedPreferences.getInstance();
}
