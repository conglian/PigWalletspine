import 'package:flutter/material.dart';

import 'PSFortuneAds.dart';
import 'ps_WebKitView.dart';
import 'ps_fortune_reward_config.dart';
import 'ps_fortune_stage_reward.dart';

final psFortuneNavigatorKey = GlobalKey<NavigatorState>();

/// 宿主在前台时发放已确认的奖励。暂时无法发放时，服务保留奖励以便恢复。
Future<bool> grantPSFortuneLandingReward(
  PSFortuneRewardRequest reward, {
  NavigatorState? navigator,
}) {
  final host = navigator ?? psFortuneNavigatorKey.currentState;
  if (host?.mounted != true ||
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
    return Future<bool>.value(false);
  }
  return grantPSFortuneStageReward(
    host!.context,
    reward.rewardId,
    rewardStage: reward.rewardStage,
    rewardAmount: reward.rewardConfigKey == PSFortuneRewardConfig.remoteKey
        ? reward.rewardAmount
        : null,
    canShowReward: () =>
        host.mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
  );
}

/// 把 WebView 和外部应用返回关联到同一次广告点击。
Future<void> openPSFortuneLanding({
  required NavigatorState navigator,
  required PSFortuneAds ads,
  required PSFortuneLandingSession session,
  required String title,
  Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
}) async {
  if (!navigator.mounted) {
    ads.cancelLanding(session);
    return;
  }

  final complete =
      onCompleted ??
      (reward) => grantPSFortuneLandingReward(reward, navigator: navigator);
  var returnedFromExternalApp = false;
  late final MaterialPageRoute<void> route;
  route = MaterialPageRoute<void>(
    builder: (_) => PSWebkitview(
      url: session.landingPage.toString(),
      title: title,
      onExternalReturn: () {
        // 外部返回时只移除对应的落地页，保留后来覆盖它的路由。
        final binding = WidgetsBinding.instance;
        binding.addPostFrameCallback((_) {
          if (!navigator.mounted || !route.isActive) return;
          returnedFromExternalApp = true;
          if (route.isCurrent) {
            navigator.pop();
          } else {
            navigator.removeRoute(route);
          }
        });
        binding.ensureVisualUpdate();
      },
    ),
  );
  late final Future<void> closed;
  try {
    closed = navigator.push(route);
  } catch (_) {
    ads.cancelLanding(session);
    rethrow;
  }
  ads.markLandingOpened(session, onCompleted: complete);
  await closed;
  await ads.finishLanding(
    session,
    onCompleted: complete,
    fromExternalReturn: returnedFromExternalApp,
  );
}
