import 'package:flutter/widgets.dart';

import '../PSDialog/PSDialog.dart';
import 'ps_LocalProvider.dart';
import 'ps_extension_help.dart';
import 'ps_fortune_reward_config.dart';

double? getPSFortuneRewardAmount(int stage) {
  final provider = PSLocalProvider.instance;
  // A recovered diamond reward can outlive the transition to gold.
  final progress = stage == 1 && stage < provider.ps_pig_level
      ? double.infinity
      : provider.ps_pig_level_index;
  return PSFortuneRewardConfig.instance.rewardForStage(
    stage,
    balance: provider.ps_dolas_number,
    progress: progress,
  );
}

/// 按奖励 ID 去重入账。奖励横幅沿用点击时的阶段和金额，其他版位按入账时的阶段取奖。
Future<bool> grantPSFortuneStageReward(
  BuildContext? context,
  String taskId, {
  required bool Function() canShowReward,
  int? rewardStage,
  double? rewardAmount,
}) async {
  final provider = PSLocalProvider.instance;
  if (await provider.hasCreditedFortuneReward(taskId)) return true;

  final stage = rewardStage ?? provider.ps_pig_level;
  final amount = rewardAmount ?? getPSFortuneRewardAmount(stage);
  if (amount == null) return false;
  final saved = await provider.creditFortuneReward(
    taskId: taskId,
    stage: stage,
    amount: amount,
    allowPreviousStage: rewardStage != null,
  );
  if (!saved) return provider.hasCreditedFortuneReward(taskId);

  if (context != null && context.mounted && canShowReward()) {
    await context.showAutoDismissDialog(
      context: context,
      child: PSPoGetAwardDog(award: amount, pigLevel: stage),
      waitForDismissal: true,
    );
  }
  return true;
}
