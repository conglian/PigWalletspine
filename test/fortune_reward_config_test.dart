import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_reward_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled Fortune configuration has separate stage schedules',
    () async {
      final config = PSFortuneRewardConfig();
      await config.ensureLoaded();
      expect(config.taskNum, 1);

      for (final (stage, value, min, max) in [
        (0, 0.0, 5, 10),
        (0, 50.0, 2, 5),
        (0, 90.0, 1, 2),
        (0, 95.0, 0.5, 0.8),
        (0, 100.0, 0.5, 0.8),
        (1, 0.0, 2, 3),
        (1, 5.0, 1, 2),
        (1, 10.0, 0.5, 0.8),
        (1, 15.0, 0.1, 0.5),
        (1, 19.0, 0.01, 0.05),
        (1, 20.0, 0.01, 0.05),
        (2, 0.0, 1, 2),
        (2, 5.0, 0.5, 0.8),
        (2, 8.0, 0.01, 0.02),
        (2, 10.0, 0.01, 0.02),
      ]) {
        final amount = config.rewardForStage(
          stage,
          balance: stage == 0 ? value : 0,
          progress: stage == 0 ? 0 : value,
        );
        expect(
          amount,
          inInclusiveRange(min, max),
          reason: 'stage $stage at $value',
        );
      }
    },
  );

  test(
    'remote values replace valid stages and missing task count defaults to one',
    () async {
      final config = PSFortuneRewardConfig();
      await config.applyRemote('''
    {
      "task_num": 3,
      "money_prize": [
        {"first_number": 0, "end_number": 100, "type": 0, "prize": [44, 44]}
      ],
      "diamond_prize": [
        {"first_number": 0, "end_number": 20, "type": 1, "prize": [7, 7]}
      ],
      "gold_prize": [
        {"first_number": 0, "end_number": 10, "type": 2, "prize": [4, 4]}
      ]
    }
    ''');
      expect(config.taskNum, 3);
      for (final (stage, amount) in [(0, 44), (1, 7), (2, 4)]) {
        expect(config.rewardForStage(stage, balance: 1, progress: 1), amount);
      }

      await expectLater(config.applyRemote('invalid'), throwsFormatException);
      expect(config.taskNum, 1);
      expect(
        config.rewardForStage(0, balance: 1, progress: 1),
        inInclusiveRange(5, 10),
      );
      expect(await config.applyRemote('{"task_num":2}'), 2);
      expect(config.taskNum, 2);
      expect(await config.applyRemote('{"task_num":0}'), 0);
      expect(config.taskNum, 1);
      expect(await config.applyRemote(''), isNull);
      expect(config.taskNum, 1);
      await config.applyRemote('{"gold_prize":[{"prize":[4,3]}]}');
      expect(config.taskNum, 1);
      expect(
        config.rewardForStage(2, balance: 1, progress: 1),
        inInclusiveRange(1, 2),
      );
    },
  );
}
