import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// 打开时选定环境，两种返回方式均核验本次点击锁定的任务。
Future<void> openPSFortuneLanding({
  required NavigatorState navigator,
  required PSFortuneAds ads,
  required PSFortuneLandingSession session,
  required String title,
  Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
}) async {
  final url = session.landingPage;
  if (!navigator.mounted ||
      url.host.isEmpty ||
      (url.scheme != 'https' && url.scheme != 'http')) {
    ads.cancelLanding(session);
    return;
  }

  final complete =
      onCompleted ??
      (reward) => grantPSFortuneLandingReward(reward, navigator: navigator);
  void markOpened() => ads.markLandingOpened(session, onCompleted: complete);

  final external = ads.openLandingExternally;
  if (external) {
    if (!await _openInBrowser(url, markOpened)) {
      ads.cancelLanding(session);
      return;
    }
  } else {
    try {
      await _openInApp(navigator, url, title);
    } catch (_) {
      ads.cancelLanding(session);
      rethrow;
    }
    // beginClick 已锁定任务。等路由关闭才交给服务，避免临时切后台提前核验。
    markOpened();
  }
  await ads.finishLanding(
    session,
    onCompleted: complete,
    fromExternalReturn: external,
  );
}

Future<void> _openInApp(NavigatorState navigator, Uri url, String title) async {
  late final MaterialPageRoute<void> route;
  route = MaterialPageRoute<void>(
    builder: (_) => PSWebkitview(
      url: url.toString(),
      title: title,
      onExternalReturn: () {
        // H5 拉起商店等外部应用后，只移除本次落地页，保留上层弹窗。
        final binding = WidgetsBinding.instance;
        binding.addPostFrameCallback((_) {
          if (!navigator.mounted || !route.isActive) return;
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
  await navigator.push(route);
}

Future<bool> _openInBrowser(Uri url, VoidCallback markOpened) async {
  // 系统可能先切到浏览器，随后才返回 launchUrl 的结果。
  final departed = Completer<void>();
  final returned = Completer<void>();
  final listener = AppLifecycleListener(
    onStateChange: (state) {
      if (state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused) {
        if (!departed.isCompleted) departed.complete();
      } else if (state == AppLifecycleState.resumed &&
          departed.isCompleted &&
          !returned.isCompleted) {
        returned.complete();
      }
    },
  );
  try {
    final opened = await launchUrl(
      url,
      mode: LaunchMode.externalApplication,
    ).timeout(const Duration(seconds: 5));
    if (!opened) return false;
    // 只限制离开应用的等待时间，不限制用户在浏览器中停留的时间。
    await departed.future.timeout(const Duration(seconds: 3));
    markOpened();
    await returned.future;
    return true;
  } on Exception catch (error) {
    debugPrint('FA browser launch failed: ${error.runtimeType}');
    return false;
  } finally {
    listener.dispose();
  }
}
