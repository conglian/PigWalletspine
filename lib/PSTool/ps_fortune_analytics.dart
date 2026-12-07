import 'PSFortuneAds.dart';
import 'PSTBAEventTool.dart';

void Function(String, Map<String, dynamic>)? psFortuneAnalyticsSink;

void startPSFortuneAnalytics() {
  psFortuneAnalyticsSink = ps_event_fire;
  final ads = PSFortuneAds.instance;
  ads.setEventReporter(
    (event, placement, {required popup, revenue}) => reportPSFortuneEvent(
      event.analyticsName,
      placement,
      popup: popup,
      revenue: revenue,
      payoutTaskCount: ads.payoutTaskCount,
    ),
  );
}

void reportPSFortuneEvent(
  String name,
  PSFortunePlacement placement, {
  bool popup = false,
  num? revenue,
  int? payoutTaskCount,
}) {
  final sink = psFortuneAnalyticsSink;
  if (sink == null) return;
  final isRevenue = name == 'fa_revenue';
  if (isRevenue && revenue == null) return;

  final taskNum = switch (placement) {
    PSFortunePlacement.tasks =>
      payoutTaskCount ?? PSFortuneAds.instance.payoutTaskCount,
    PSFortunePlacement.quizRewardBanner ||
    PSFortunePlacement.wheelRewardBanner => 3,
    PSFortunePlacement.homeIcon ||
    PSFortunePlacement.quizIcon ||
    PSFortunePlacement.wheelIcon => popup ? 5 : 4,
    PSFortunePlacement.wheelBanner => null,
  };
  if (taskNum == null) return;

  final page = switch (placement) {
    PSFortunePlacement.homeIcon => 'home',
    PSFortunePlacement.quizIcon => 'quiz',
    PSFortunePlacement.wheelIcon => 'wheel',
    PSFortunePlacement.quizRewardBanner ||
    PSFortunePlacement.wheelRewardBanner => 'pop',
    PSFortunePlacement.tasks => name == 'fa_impression' ? 'cash' : null,
    PSFortunePlacement.wheelBanner => null,
  };
  final hasPage = switch (name) {
    'fa_impression' || 'fa_click' || 'fa_task_complete' => true,
    _ => false,
  };
  sink(name, {
    if (hasPage || name == 'fa_return' || isRevenue) 'task_num': taskNum,
    if (hasPage && page != null) 'page': page,
    if (isRevenue) 'revenue': revenue,
  });
}
