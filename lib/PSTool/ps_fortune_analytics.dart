import 'PSFortuneAds.dart';
import 'PSTBAEventTool.dart';

void Function(String, Map<String, dynamic>)? psFortuneAnalyticsSink;

/// 缓存配置和新配置可能先后到达，按顺序写入同一个 TBA 用户属性。
class PSFortuneGroupReporter {
  String? _lastReported;
  Future<void> _pending = Future<void>.value();

  Future<void> report(String group) {
    if (group.isEmpty) return Future<void>.value();
    return _pending = _pending.then((_) async {
      if (group == _lastReported) return;
      if (await ps_user_event_fire('fa_group', group)) {
        _lastReported = group;
      }
    });
  }
}

void startPSFortuneAnalytics() {
  psFortuneAnalyticsSink = ps_event_fire;
  final ads = PSFortuneAds.instance;
  ads.setEventReporter(
    (event, placement, {required popup, revenue}) =>
        reportPSFortuneEvent(event.analyticsName, placement, revenue: revenue),
  );
}

void reportPSFortuneEvent(
  String name,
  PSFortunePlacement placement, {
  num? revenue,
}) {
  final sink = psFortuneAnalyticsSink;
  if (sink == null) return;
  final isRevenue = name == 'fa_revenue';
  if (isRevenue && (revenue == null || !revenue.isFinite || revenue <= 0)) {
    return;
  }

  final placementName = switch (placement) {
    PSFortunePlacement.homeIcon => 'home_icon',
    PSFortunePlacement.quizIcon => 'quiz_icon',
    PSFortunePlacement.wheelIcon => 'wheel_icon',
    PSFortunePlacement.tasks => 'cash_task',
    PSFortunePlacement.quizRewardBanner => 'quizpop_banner',
    PSFortunePlacement.wheelRewardBanner => 'wheelpop_banner',
    PSFortunePlacement.wheelBanner => null,
  };
  if (placementName == null) return;

  final page = switch (placement) {
    PSFortunePlacement.homeIcon => 'home',
    PSFortunePlacement.quizIcon => 'quiz',
    PSFortunePlacement.wheelIcon => 'wheel',
    PSFortunePlacement.quizRewardBanner ||
    PSFortunePlacement.wheelRewardBanner => 'pop',
    PSFortunePlacement.tasks => 'cash',
    PSFortunePlacement.wheelBanner => null,
  };
  final hasPage = switch (name) {
    'fa_impression' || 'fa_click' || 'fa_task_complete' => true,
    _ => false,
  };
  sink(name, {
    if (hasPage || name == 'fa_request' || name == 'fa_return' || isRevenue)
      psTbaTaskKey: placementName,
    if (hasPage && page != null) 'page': page,
    if (isRevenue) 'revenue': revenue,
  });
}
