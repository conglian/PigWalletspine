import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../PSBase/PSTbaBar.dart';
import 'PSFortuneAds.dart';
import 'PSLocale.dart';
import 'ps_fortune_analytics.dart';
import 'ps_fortune_landing.dart';
import 'ps_fortune_offer_dialog.dart';
import 'ps_fortune_reward_config.dart';
import 'ps_fortune_stage_reward.dart';

/// Fortune Ads 的图片入口。首帧解码成功后，图片区域即可点击。
class PSFortuneAdEntry extends StatefulWidget {
  const PSFortuneAdEntry({
    super.key,
    required this.placement,
    required this.size,
    this.tabIndex,
    this.padding = EdgeInsets.zero,
    this.onTaskCompleted,
    this.rewardStage,
    this.ads,
  });

  /// 广告接管原奖励弹窗的返回值，业务页面据此跳过后续提示。
  static const int rewardLandingResult = -1;

  final PSFortunePlacement placement;
  final int? tabIndex;
  final Size size;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTaskCompleted;
  final int? rewardStage;
  final PSFortuneAds? ads;

  @override
  State<PSFortuneAdEntry> createState() => _PSFortuneAdEntryState();
}

class _PSFortuneAdEntryState extends State<PSFortuneAdEntry>
    with WidgetsBindingObserver {
  final _artwork = GlobalKey();
  bool _reportedChance = false;
  ModalRoute<dynamic>? _route;
  ScrollPosition? _scrollPosition;
  PSFortuneCreative? _decodedCreative;
  bool _checkScheduled = false;
  bool _opening = false;

  PSFortuneAds get _ads => widget.ads ?? PSFortuneAds.instance;
  bool get _selected =>
      widget.tabIndex == null ||
      PigTabController.currentIndex.value == widget.tabIndex;
  bool get _visible =>
      _selected &&
      _route?.isCurrent != false &&
      (widget.placement.isRewardBanner
          ? (_route?.animation?.value ?? 1) > 0
          : (_route?.animation?.isCompleted ?? true)) &&
      (_route?.secondaryAnimation?.isDismissed ?? true) &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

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
    if (!identical(_route, route)) {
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
  void didUpdateWidget(covariant PSFortuneAdEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ads != widget.ads ||
        oldWidget.placement != widget.placement ||
        oldWidget.tabIndex != widget.tabIndex) {
      _reportedChance = false;
      _decodedCreative = null;
      _scheduleCheck();
    }
  }

  void _routeChanged(AnimationStatus _) => _scheduleCheck();

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_routeChanged);
    _route?.secondaryAnimation?.removeStatusListener(_routeChanged);
    _scrollPosition?.removeListener(_scheduleCheck);
    WidgetsBinding.instance.removeObserver(this);
    PigTabController.currentIndex.removeListener(_tabChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleCheck();
    }
  }

  @override
  void didChangeMetrics() => _scheduleCheck();

  void _tabChanged() {
    if (widget.tabIndex == null) return;
    if (!_selected) {
      _reportedChance = false;
    }
    _scheduleCheck();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PSFortuneCreative?>(
      valueListenable: _ads.creative(widget.placement),
      builder: (context, creative, _) {
        if (!_selected || creative == null) {
          _decodedCreative = null;
          return const SizedBox.shrink();
        }

        final title = creative.title.isEmpty
            ? PSLocale.tr('More Fun')
            : creative.title;
        return Image.memory(
          creative.imageBytes,
          key: ObjectKey(creative),
          width: widget.size.width,
          height: widget.size.height,
          cacheWidth:
              (widget.size.width * MediaQuery.devicePixelRatioOf(context))
                  .ceil(),
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) {
            _decodedCreative = null;
            return const SizedBox.shrink();
          },
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame == null) {
              // A cached creative can need a new image decode when its tab returns.
              _decodedCreative = null;
              if (widget.placement.isRewardBanner) {
                // 预留缓存横幅的尺寸，避免首帧解码时弹窗跳动。
                return Padding(
                  padding: widget.padding,
                  child: SizedBox.fromSize(size: widget.size),
                );
              }
              return const SizedBox.shrink();
            }
            if (!identical(_decodedCreative, creative)) {
              _decodedCreative = creative;
              _scheduleCheck();
            }
            return Padding(
              padding: widget.padding,
              child: Semantics(
                button: true,
                label: title,
                child: GestureDetector(
                  key: _artwork,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openCreative(creative, title),
                  child: child,
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _checkScheduled = false;
      _reportVisibleCreative();
    });
    binding.ensureVisualUpdate();
  }

  void _reportVisibleCreative() {
    if (!mounted || !_visible) return;
    if (!_reportedChance) {
      _reportedChance = true;
      reportPSFortuneEvent('fa_chance', widget.placement);
    }
    if (_opening) return;
    final creative = _decodedCreative;
    if (creative == null ||
        !identical(_ads.creative(widget.placement).value, creative) ||
        !isPSFortuneOfferInViewport(_artwork.currentContext)) {
      return;
    }
    final ads = _ads;
    if (ads.claimFirstImpression(creative.placement)) {
      reportPSFortuneEvent('fa_impression', creative.placement);
      unawaited(ads.reportImpression(creative));
    }
  }

  Future<void> _openCreative(PSFortuneCreative creative, String title) async {
    if (_opening || !_visible) return;
    _reportVisibleCreative();
    final ads = _ads;
    final route = _route;
    final navigator = Navigator.of(context);
    final legacyCompletion = widget.onTaskCompleted;
    final rewardStage = widget.rewardStage;
    final rewardAmount = rewardStage == null
        ? null
        : getPSFortuneRewardAmount(rewardStage);
    if (rewardStage != null && rewardAmount == null) return;
    // 会话固定被点击的广告和弹窗奖励，再用该会话核验返回结果。
    final session = ads.beginCreativeClick(
      creative,
      rewardStage: rewardStage,
      rewardAmount: rewardAmount,
      rewardConfigKey: rewardAmount == null
          ? null
          : PSFortuneRewardConfig.remoteKey,
    );
    if (session == null) return;

    _opening = true;
    var handedOff = false;
    try {
      reportPSFortuneEvent('fa_click', creative.placement);
      final popup = creative.placement.isIcon ? creative.popupImageBytes : null;
      if (popup != null) {
        reportPSFortuneEvent('fa_chance', creative.placement, popup: true);
        final accepted = await showPSFortuneOfferDialog(
          context,
          imageBytes: popup,
          title: title,
          onImpression: () {
            if (!mounted) return;
            if (ads.claimFirstImpression(creative.placement, popup: true)) {
              reportPSFortuneEvent(
                'fa_impression',
                creative.placement,
                popup: true,
              );
            }
          },
        );
        if (!accepted) return;
        reportPSFortuneEvent('fa_click', creative.placement, popup: true);
        if (!_canContinueFrom(route)) return;
      }

      if (rewardStage != null && rewardAmount != null) {
        if (route == null || route.navigator != navigator || !route.isCurrent) {
          return;
        }
        // 等原奖励弹窗退场完成，再打开落地页。
        navigator.pop(PSFortuneAdEntry.rewardLandingResult);
        await route.completed;
        if (!navigator.mounted) return;
      }

      handedOff = true;
      await openPSFortuneLanding(
        navigator: navigator,
        ads: ads,
        session: session,
        title: title,
        onCompleted: legacyCompletion == null
            ? null
            : (_) async {
                if (!_canContinueFrom(route)) return false;
                legacyCompletion();
                return true;
              },
      );
    } finally {
      if (!handedOff) ads.cancelLanding(session);
      _opening = false;
      if (mounted) _scheduleCheck();
    }
  }

  bool _canContinueFrom(ModalRoute<dynamic>? route) =>
      mounted && _selected && (route?.isCurrent ?? true);
}

bool isPSFortuneOfferInViewport(BuildContext? context) {
  final box = context?.findRenderObject();
  if (context == null ||
      box is! RenderBox ||
      !box.attached ||
      !box.hasSize ||
      box.size.isEmpty) {
    return false;
  }

  // Sliver 可能保留屏幕外子节点，需确认父级实际绘制它。
  RenderObject child = box;
  for (var parent = child.parent; parent != null; parent = child.parent) {
    if (!parent.paintsChild(child)) return false;
    if (parent is RenderAbstractViewport &&
        !parent.paintBounds.overlaps(
          MatrixUtils.transformRect(
            box.getTransformTo(parent),
            box.paintBounds,
          ),
        )) {
      return false;
    }
    child = parent;
  }

  final view = View.of(context);
  final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  return screen.overlaps(
    MatrixUtils.transformRect(box.getTransformTo(null), box.paintBounds),
  );
}
