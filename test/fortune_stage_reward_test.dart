import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final provider = PSLocalProvider.instance;
  const notificationChannel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async {
    await PSLocale.initialize(const Locale('en', 'US'));
    await PSNumberHelpers().initNumberModel();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(notificationChannel, null);
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('a Fortune cash task is added once across a local reload', (
    tester,
  ) async {
    final cashKey = provider.ps_dolas_numberName;
    final oldCashKey = provider.ps_dolas_old_numberName;
    SharedPreferences.setMockInitialValues({cashKey: 1.0, oldCashKey: 2.0});
    messenger.setMockMethodCallHandler(notificationChannel, (_) async => null);
    await provider.init();

    Future<bool> credit() => provider.creditFortuneReward(
      taskId: 'cash-task',
      stage: 0,
      amount: 0.75,
    );

    expect(await Future.wait([credit(), credit()]), [true, false]);
    expect(provider.ps_dolas_number, 1.75);
    expect(provider.ps_dolas_old_number, 2.75);
    expect(await provider.updatedouble(cashKey, 1.5), isTrue);
    expect(provider.ps_dolas_number, 3.25);
    expect(provider.ps_dolas_old_number, 4.25);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(cashKey), 2.5);
    expect(prefs.getDouble(oldCashKey), 3.5);
    SharedPreferences.setMockInitialValues({
      for (final key in prefs.getKeys()) key: prefs.get(key)!,
    });
    await provider.init();

    expect(await credit(), isFalse);
    expect(provider.ps_dolas_number, 3.25);
    expect(provider.ps_dolas_old_number, 4.25);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('local diamond and gold rewards stay with their stage', (
    tester,
  ) async {
    final stageKey = provider.ps_pig_levelName;
    final progressKey = provider.ps_pig_level_indexName;
    SharedPreferences.setMockInitialValues({stageKey: 1, progressKey: 17.0});
    await provider.init();

    Future<bool> credit(String taskId, int stage, double amount) => provider
        .creditFortuneReward(taskId: taskId, stage: stage, amount: amount);

    expect(await credit('diamond-task', 1, 1.25), isTrue);
    expect(await credit('other-for-gold-stage', 2, 1), isFalse);
    expect(provider.ps_pig_level_index, 18.25);

    expect(
      await provider.updatedouble(progressKey, provider.ps_pig_level_index + 1),
      isTrue,
    );
    expect(provider.ps_pig_level_index, 19.25);
    expect(
      (await SharedPreferences.getInstance()).getDouble(progressKey),
      18.0,
    );

    expect(await credit('upgrade-task', 1, 1), isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(provider.ps_pig_level, 2);
    expect(provider.ps_pig_level_index, 0);
    expect(await credit('diamond-task', 2, 1.25), isFalse);
    expect(await credit('gold-task', 2, 0.5), isTrue);
    await provider.init();

    expect(provider.ps_pig_level_index, 0.5);
    expect(provider.ps_dolas_number, 0);
    await tester.pump(const Duration(seconds: 1));
  });
}
