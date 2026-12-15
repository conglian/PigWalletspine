import 'PSFortuneAds.dart';
import 'PSTBAEventTool.dart';

void Function(String, Map<String, dynamic>)? psFortuneAnalyticsSink;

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

  final taskNum = switch (placement) {
    PSFortunePlacement.homeIcon => 'home_icon',
    PSFortunePlacement.quizIcon => 'quiz_icon',
    PSFortunePlacement.wheelIcon => 'wheel_icon',
    PSFortunePlacement.tasks => 'cash_task',
    // 埋点版位按 1.0.7 迭代文档第 4 节定义，独立于 fa_config 的开关键。
    PSFortunePlacement.quizRewardBanner => 'wheelpop_banner',
    PSFortunePlacement.wheelRewardBanner => 'quizpop_banner',
    PSFortunePlacement.wheelBanner => null,
  };
  if (taskNum == null) return;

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
      'task_num': taskNum,
    if (hasPage && page != null) 'page': page,
    if (isRevenue) 'revenue': revenue,
  });
}
