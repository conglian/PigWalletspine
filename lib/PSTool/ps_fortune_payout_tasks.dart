import 'dart:async';

import 'package:flutter/material.dart';

import '../PSBase/PSTbaBar.dart';
import 'PSFortuneAdEntry.dart';
import 'PSFortuneAds.dart';
import 'PSLocale.dart';
import 'PSResponsive.dart';
import 'ps_fortune_analytics.dart';
import 'ps_fortune_landing.dart';
import 'ps_img.dart';
import 'ps_stroke_text.dart';

/// 提现页的互动任务列表，展示当前批次并上报首次可见的素材。
class PSFortunePayoutTasks extends StatefulWidget {
  const PSFortunePayoutTasks({
    super.key,
    required this.ads,
    required this.onCompleted,
    this.rewardStage = 0,
    this.tabIndex = PigTabController.cashIndex,
  });

  final PSFortuneAds ads;
  final Future<bool> Function(String rewardId) onCompleted;
  final int rewardStage;
  final int tabIndex;

  @override
  State<PSFortunePayoutTasks> createState() => _PSFortunePayoutTasksState();
}

class _PSFortunePayoutTasksState extends State<PSFortunePayoutTasks>
    with
        WidgetsBindingObserver,
        AutomaticKeepAliveClientMixin<PSFortunePayoutTasks> {
  final _rows = <String, GlobalKey>{};
  bool _reportedChance = false;
  List<PSFortunePayoutOffer>? _renderedOffers;
  ModalRoute<dynamic>? _route;
  ScrollPosition? _scrollPosition;
  bool _checkScheduled = false;
  bool _opening = false;

  bool get _selected => PigTabController.currentIndex.value == widget.tabIndex;
  bool get _visible =>
      _selected &&
      _route?.isCurrent != false &&
      (_route?.animation?.isCompleted ?? true) &&
      (_route?.secondaryAnimation?.isDismissed ?? true) &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    PigTabController.currentIndex.addListener(_tabChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _route?.animation?.removeStatusListener(_routeChanged);
      _route?.secondaryAnimation?.removeStatusListener(_routeChanged);
      _route = route;
      route?.animation?.addStatusListener(_routeChanged);
      route?.secondaryAnimation?.addStatusListener(_routeChanged);
    }
    final position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _scrollPosition)) {
      _scrollPosition?.removeListener(_scheduleCheck);
      _scrollPosition = position;
      position?.addListener(_scheduleCheck);
    }
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(covariant PSFortunePayoutTasks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ads != widget.ads || oldWidget.tabIndex != widget.tabIndex) {
      _reportedChance = false;
      _renderedOffers = null;
      _scheduleCheck();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleCheck();
    }
  }

  @override
  void didChangeMetrics() => _scheduleCheck();

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_routeChanged);
    _route?.secondaryAnimation?.removeStatusListener(_routeChanged);
    _scrollPosition?.removeListener(_scheduleCheck);
    PigTabController.currentIndex.removeListener(_tabChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _routeChanged(AnimationStatus _) => _scheduleCheck();

  void _tabChanged() {
    if (!_selected) {
      _reportedChance = false;
    }
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _checkScheduled = false;
      _checkVisibleOffers();
    });
    binding.ensureVisualUpdate();
  }

  void _checkVisibleOffers() {
    if (!mounted || !_visible) return;
    if (!_reportedChance) {
      _reportedChance = true;
      reportPSFortuneEvent('fa_chance', PSFortunePlacement.tasks);
    }
    if (_opening) return;
    final ads = widget.ads;
    final offers = ads.payoutOffers.value;
    if (!identical(offers, _renderedOffers)) return;
    var hasVisibleOffer = false;
    for (final offer in offers) {
      if (!isPSFortuneOfferInViewport(_rows[offer.rewardId]?.currentContext)) {
        continue;
      }
      hasVisibleOffer = true;
      if (ads.claimFirstPayoutImpression(offer)) {
        unawaited(ads.reportPayoutImpression(offer));
      }
    }

    // 冷启动后的首张可见卡片触发页面曝光。
    if (hasVisibleOffer && ads.claimFirstImpression(PSFortunePlacement.tasks)) {
      reportPSFortuneEvent(
        'fa_impression',
        PSFortunePlacement.tasks,
        payoutTaskCount: ads.payoutTaskCount,
      );
    }
  }

  Future<void> _openOffer(PSFortunePayoutOffer offer) async {
    if (_opening || !_visible || offer.completed) return;
    _checkVisibleOffers();
    final navigator = Navigator.of(context);
    final ads = widget.ads;
    final onCompleted = widget.onCompleted;
    final session = ads.beginPayoutClick(offer);
    if (session == null) return;

    setState(() => _opening = true);
    try {
      reportPSFortuneEvent(
        'fa_click',
        PSFortunePlacement.tasks,
        payoutTaskCount: ads.payoutTaskCount,
      );
      await openPSFortuneLanding(
        navigator: navigator,
        ads: ads,
        session: session,
        title: _offerTitle(offer),
        onCompleted: (request) => onCompleted(request.rewardId),
      );
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        _scheduleCheck();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rewardIcon = switch (widget.rewardStage) {
      1 => 'ps_domand_s',
      2 => 'ps_zhuan_smail',
      _ => 'ps_dolas_1',
    };
    return ValueListenableBuilder<List<PSFortunePayoutOffer>>(
      valueListenable: widget.ads.payoutOffers,
      builder: (context, offers, _) {
        _renderedOffers = offers;
        final ids = offers.map((offer) => offer.rewardId).toSet();
        _rows.removeWhere((id, _) => !ids.contains(id));
        _scheduleCheck();
        if (offers.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFE7EEF0),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                spacing: 7,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final offer in offers)
                    _PayoutOfferRow(
                      key: _rows.putIfAbsent(offer.rewardId, GlobalKey.new),
                      offer: offer,
                      rewardIcon: rewardIcon,
                      onGo: _opening ? null : () => _openOffer(offer),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _offerTitle(PSFortunePayoutOffer offer) =>
    offer.title.isEmpty ? PSLocale.tr('More Fun') : offer.title;

class _PayoutOfferRow extends StatelessWidget {
  const _PayoutOfferRow({
    super.key,
    required this.offer,
    required this.rewardIcon,
    required this.onGo,
  });

  final PSFortunePayoutOffer offer;
  final String rewardIcon;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final offerTitle = _offerTitle(offer);
    final title = offer.target > 0
        ? '$offerTitle(${offer.progress}/${offer.target})'
        : offerTitle;
    final goLabel = PSLocale.tr('Go');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFD6DFE2),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 6, 7),
        child: Row(
          children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: const TextStyle(
                  color: Color(0xFF733A1B),
                  fontFamily: 'Black_mianfeiziti',
                  fontFamilyFallback: psFontFallback,
                  height: 1.15,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PSImg(
                          name: rewardIcon,
                          width: 31,
                          height: 23,
                          fit: BoxFit.contain,
                        ),
                      ],
                    ),
                    if (offer.description.isNotEmpty)
                      Text(
                        offer.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'PSFallback',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 98,
              height: 48,
              child: offer.completed
                  ? Icon(
                      Icons.check_circle_outline,
                      color: const Color(0xFF0C7A29),
                      semanticLabel: PSLocale.tr('Completed'),
                    )
                  : TextButton(
                      onPressed: onGo,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Opacity(
                        opacity: onGo == null ? 0.55 : 1,
                        child: Semantics(
                          label: goLabel,
                          excludeSemantics: true,
                          child: Container(
                            width: 98,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              image: PSDImg('ps_cah_green_s'),
                            ),
                            child: PSStrokeText(
                              text: goLabel,
                              size: 12,
                              color: Colors.white,
                              weight: FontWeight.w900,
                              skWidth: 1,
                              skColor: const Color(0xFF025003),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
