import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:adjust_sdk/adjust.dart';
import 'package:adjust_sdk/adjust_ad_revenue.dart';
import 'package:cloudx_flutter/cloudx.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:piggywalletspinearn/PSDialog/PSDialog.dart';
import 'package:piggywalletspinearn/PSTool/PSLocale.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_init_sdk.dart';
import 'package:thinkup_sdk/at_interstitial.dart';
import 'package:thinkup_sdk/at_interstitial_response.dart';
import 'package:thinkup_sdk/at_listener.dart';
import 'package:thinkup_sdk/at_rewarded.dart';
import 'package:thinkup_sdk/at_rewarded_response.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import '../PSModel/PSAdModel.dart';
import '../PSPigVC/PSPigCash.dart';
import 'PSFKManger.dart';
import 'PSNumberHelpers.dart';
import 'PSTBAEventTool.dart';
import 'ps_user_properties.dart';

Map<String, dynamic> ps_defaultAdConfig = {
  "group_name": "",
  "group_id": [],
  "jcyduijc": 100,
  "ewmgvdvf": 100,
  "nskdh_switch": true,
  "nskdh_int": [
    {
      "twbvgilf": "n1hb96qs9lv47j",
      "gjqlbdeg": "topon",
      "ntuoinuo": "interstitial",
      "mtnbnrsg": 3000
    }
  ],
  "nskdh_rv": [
    {
      "twbvgilf": "n1hb96qs9lusc4",
      "gjqlbdeg": "topon",
      "ntuoinuo": "reward",
      "mtnbnrsg": 3000
    }
  ]
};

class PSPigAdModel {
  String type;
  String source;

  double ecpm;
  String ad_identifer;
  int status;
  String networkName;
  String sdk;

  PSPigAdModel({
    required this.type,
    required this.source,
    required this.ecpm,
    required this.ad_identifer,
    required this.status,
    required this.networkName,
    required this.sdk,
  });

  String getTypeToServer() {
    if (type == "reward") {
      return "rv";
    } else {
      return "int";
    }
  }
}

class _AdShowRequest {
  _AdShowRequest(this.id, this.context, this.placeId, this.onClosed);

  final String id;
  final BuildContext context;
  final String placeId;
  final Function(bool) onClosed;
  PSPigAdModel? ad;
  DateTime? displayedAt;
  Duration? watchdogRemaining;
  Duration? watchdogStarted;
}

class _AdShowFailure {
  const _AdShowFailure(this.reason, {this.code, this.platformCode});

  factory _AdShowFailure.fromNative(String reason, Map details) {
    return _AdShowFailure(
      reason.isEmpty ? 'ad_display_failed' : reason,
      code:
          details['errorCode']?.toString() ??
          _errorCode.firstMatch(reason)?.group(1)?.trim(),
      platformCode:
          details['platformCode']?.toString() ??
          _platformErrorCode.firstMatch(reason)?.group(1)?.trim(),
    );
  }

  static final _errorCode = RegExp(
    r'\bcode:\s*\[([^\]]+)\]',
    caseSensitive: false,
  );
  static final _platformErrorCode = RegExp(
    r'\bplatformCode:\s*\[([^\]]+)\]',
    caseSensitive: false,
  );
  static final _overlapMessage = RegExp(
    r'\b52201\b|already[_ ]showing|already being shown',
    caseSensitive: false,
  );

  final String reason;
  final String? code;
  final String? platformCode;

  bool isOverlap({required bool cloudX}) {
    final platform = platformCode?.trim().toUpperCase();
    if (platform == 'TIMEOUT') return false;
    if (platform == 'ALREADY_SHOWING' ||
        platform == 'AD_ALREADY_SHOWING' ||
        platform == '52201' ||
        code == '52201' ||
        (cloudX && code == '${CloudXErrorCode.adAlreadyShowing}')) {
      return true;
    }
    return _overlapMessage.hasMatch(reason);
  }
}

class _AdLoadAttempt {
  _AdLoadAttempt(this.ad);

  final PSPigAdModel ad;
  bool succeeded = false;

  bool matches(String source, String type) =>
      ad.source == source && ad.type == type;
}

class PSPigAds with WidgetsBindingObserver {
  static final PSPigAds _instance = PSPigAds._internal();

  factory PSPigAds() {
    return _instance;
  }

  PSPigAds._internal({
    ATListener? toponListener,
    Duration Function()? monotonicNow,
  }) : _toponListener = toponListener,
       _monotonicNow = monotonicNow;

  @visibleForTesting
  PSPigAds.forTest({Duration Function()? monotonicNow})
    : this._internal(toponListener: ATListener(), monotonicNow: monotonicNow);

  @visibleForTesting
  Future<void> disposeForTest() async {
    WidgetsBinding.instance.removeObserver(this);
    _showWatchdog?.cancel();
    _watchdogClock.stop();
    _activeShow = null;
    for (final timer in _loadRetryTimers.values) {
      timer.cancel();
    }
    _loadRetryTimers.clear();
    _loadAttempts.clear();
    if (_usesAndroidBridge) {
      _cloudXBridge.setMethodCallHandler(null);
    } else {
      CloudX.setInterstitialListener(null);
      CloudX.setRewardedListener(null);
    }
    await _toponIntEvents?.cancel();
    await _toponRvEvents?.cancel();
  }

  PSAdModel? _PSPigAdModel;

  PSAdModel? psPigAdModel = PSAdModel.fromJson(ps_defaultAdConfig);

  bool _pigAdDelegateCreated = false;
  final ATListener? _toponListener;
  StreamSubscription<ATInterstitialResponse>? _toponIntEvents;
  StreamSubscription<ATRewardResponse>? _toponRvEvents;

  bool init_suc = false;

  static const _readinessTimeout = Duration(seconds: 10);
  static const _displayTimeout = Duration(seconds: 30);
  static const _closeTimeout = Duration(minutes: 2);
  static const _closeGrace = Duration(milliseconds: 350);
  static const _overlapGrace = Duration(seconds: 1);
  static const _cloudXBridge = MethodChannel(
    'com.piggywallet.spinfun.pro/cloudx',
  );
  static final _requestIdPrefix = DateTime.now().microsecondsSinceEpoch;
  static int _nextRequestId = 0;
  final Duration Function()? _monotonicNow;
  final _watchdogClock = Stopwatch()..start();

  bool get _usesAndroidBridge =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  Duration get _watchdogNow => _monotonicNow?.call() ?? _watchdogClock.elapsed;

  _AdShowRequest? _activeShow;
  Timer? _showWatchdog;
  bool _inBackground = false;
  Duration _nextNativeShowAt = Duration.zero;
  final _untrackedTimedOutUnits = <(String, String, String)>{};
  String? get quizAdPlaceID => _activeShow?.placeId;
  bool get is_showAd => someAdIsShowing();
  bool get canAutoShowOnResume =>
      !_inBackground && !is_showAd && _nativeShowDelay <= Duration.zero;

  Duration get _nativeShowDelay => _nextNativeShowAt - _watchdogNow;

  // 保存上次播放广告时间
  DateTime? _savedTime = DateTime.now();
  DateTime int_start = DateTime.now();

  DateTime read_start = DateTime.now();

  int _adShowed = 0;
  int _adClicked = 0;
  int adShowedToday = 0;
  double _adRevenues = 0.0;

  List<PSPigAdModel> _ads = [];
  static const _loadRetrySeconds = [4, 8, 16, 32, 64];
  final _loadAttempts = <String, _AdLoadAttempt>{};
  final _loadFailures = <String, int>{};
  final _loadRetryTimers = <String, Timer>{};
  final bool skipAd = false;
  final _cloudXTagsByUnit = <(String, String), List<String>>{};

  Future<void> init({PSAdModel? inputAd}) async {
    _ads = [];
    "$runtimeType init ad json,remote value is $inputAd".log();
    try {
      _PSPigAdModel = inputAd ?? psPigAdModel;
      _getCacheData();

      final hasConfiguredAds = _prepareRequest();
      _loadAttempts.removeWhere(
        (id, attempt) =>
            _findLoadIndex(id, attempt.ad.source, attempt.ad.type) == -1,
      );
      if (!hasConfiguredAds) {
        return;
      }
      if (!_usesAndroidBridge) _applyCloudXTags(_PSPigAdModel!.groupIds);
      _requestAd();
    } catch (error) {
      "$runtimeType init ad error $error".log();
    }
  }

  void _applyCloudXTags(List<String> tags) {
    for (final ad in _ads) {
      if (ad.source != 'cloudx') continue;
      final key = (ad.ad_identifer, ad.type);
      final previous = _cloudXTagsByUnit[key] ?? const [];
      if (listEquals(tags, previous)) continue;
      final setExtraParameter = ad.type == 'reward'
          ? CloudX.setRewardedExtraParameter
          : CloudX.setInterstitialExtraParameter;
      setExtraParameter(
        adUnitId: ad.ad_identifer,
        key: 'tags',
        value: tags.isEmpty ? null : tags,
      );
      _cloudXTagsByUnit[key] = tags;
    }
  }

  void addAds(List<PSAdModellist> list) {
    for (final d in list) {
      if (d.gjqlbdeg != "topon" && d.gjqlbdeg != "cloudx") {
        continue;
      }
      _ads.add(
        PSPigAdModel(
          type: d.ntuoinuo,
          source: d.gjqlbdeg,
          ecpm: 0,
          ad_identifer: d.twbvgilf,
          status: 0,
          networkName: "",
          sdk: "",
        ),
      );
    }
  }

  void _getCacheData() {
    _adShowed = PSLocalProvider.instance.ps_ad_show_number;
    _adClicked = 0;
    adShowedToday = 0;
    _adRevenues = 0;
  }

  void retryUnloadedAds() => _requestAd();

  void ps_showAd(
    BuildContext context,
    String placeID, {
    required Function(bool) onCacheResponse,
    required Function(bool) adDidClosed,
    bool mustShow = false,
    bool showDialog = true,
  }) async {
    if (skipAd) {
      await setTxProgress();
      adDidClosed(true);
      return;
    }

    final active = _activeShow;
    if (active != null) {
      "$runtimeType ad is showing,cancel this request".log();
      // A repeat tap must not run the failure action of the dialog already showing an ad.
      if (active.context != context || active.placeId != placeID) {
        onCacheResponse(false);
      }
      return;
    }

    final request = _AdShowRequest(
      '$_requestIdPrefix-${++_nextRequestId}',
      context,
      placeID,
      adDidClosed,
    );
    _activeShow = request;
    if (PSLocalProvider.instance.ps_ad_show_index >
            PSFKManger().fkModel.behavior.ad_daily_show &&
        PSFKManger().fkModel.ui.behavior == 1) {
      _releaseShow(request);
      context.tipShow(PSPopTipsToolDialog(adStatus: .adLimit));
      onCacheResponse(false);
      return;
    }

    bool restricted;
    try {
      restricted = await PSFKManger().ps_checkAllStatus().timeout(
        _readinessTimeout,
      );
    } catch (error) {
      "$runtimeType ad eligibility check failed: $error".log();
      _releaseShow(request);
      if (context.mounted) onCacheResponse(false);
      return;
    }
    if (!context.mounted || _inBackground) {
      _releaseShow(request);
      if (context.mounted) onCacheResponse(false);
      return;
    }
    if (restricted) {
      _releaseShow(request);
      '风控不发起广告显示'.log();
      PSDialogTool.toast(
        context,
        PSLocale.tr("Something went wrong, please try again later."),
      );
      ps_event_fire('ps_fk_un', {});
      onCacheResponse(false);
      return;
    }

    final type = placeID.contains("rv") ? "reward" : "interstitial";
    final compare = _PSPigAdModel?.nskdh_switch ?? false;
    ps_event_fire('nskdh_ad_chance', {
      'ad_pos_id': placeID,
      'ad_show_request_id': request.id,
    });
    final cooldown = _nativeShowDelay;
    if (cooldown > Duration.zero) await Future<void>.delayed(cooldown);

    final candidates = _ads.where((ad) {
      return ad.status == 1 && _matchesShowType(ad, type, compare);
    }).toList()..sort((a, b) => b.ecpm.compareTo(a.ecpm));
    final deadline = Stopwatch()..start();
    var failure = 'notPrepared';
    PSPigAdModel? lastChecked;
    for (final ad in candidates) {
      if (!context.mounted || _inBackground) break;
      final remaining = _readinessTimeout - deadline.elapsed;
      if (remaining <= Duration.zero) break;
      lastChecked = ad;
      var ready = false;
      try {
        ready = await _isAdReady(ad).timeout(remaining);
      } on TimeoutException {
        failure = 'ad_readiness_timeout';
      } catch (error) {
        failure = 'ad_readiness_error';
        "$runtimeType ad readiness check failed: $error".log();
      }

      // Config can replace the cache while the SDK is checking a unit.
      if (!context.mounted || _inBackground) break;
      if (!_ads.contains(ad)) continue;
      if (!ready) {
        _reloadAd(ad);
        if (failure == 'ad_readiness_timeout') break;
        continue;
      }
      request.ad = ad;
      ad.status = 2;
      _resetShowWatchdog(request, _displayTimeout);
      "$runtimeType show ad [$placeID], type=${ad.type}, id=${ad.ad_identifer}"
          .log();
      unawaited(_dispatchShow(request, ad));
      return;
    }

    _releaseShow(request);
    if (!context.mounted) return;
    if (!_inBackground) {
      _reportShowFailure(
        request,
        failure,
        stage: _PSPigAdModel == null
            ? 'initialization'
            : candidates.isEmpty
            ? 'inventory'
            : 'readiness',
        candidate: lastChecked,
      );
      if (candidates.isEmpty && showDialog) showfaildDiolog(context);
      _requestAd(defaultIndex: _findNotRequestingAds(type, compare));
    }
    onCacheResponse(false);
  }

  bool _matchesShowType(PSPigAdModel ad, String type, bool compare) =>
      ad.type == type || (compare && type == 'reward');

  List<int> _findNotRequestingAds(String adType, bool compare) {
    final result = <int>[];
    for (int i = 0; i < _ads.length; i++) {
      if (_ads[i].status == 0 && _matchesShowType(_ads[i], adType, compare)) {
        result.add(i);
      }
    }
    return result;
  }

  Future<bool> _isAdReady(PSPigAdModel ad) {
    final id = ad.ad_identifer;
    final rewarded = ad.type == "reward";
    if (ad.source == "cloudx") {
      if (_usesAndroidBridge) {
        return _cloudXBridge
            .invokeMethod<bool>('isReady', _cloudXPlacement(ad))
            .then((ready) => ready == true);
      }
      return rewarded
          ? CloudX.isRewardedReady(adUnitId: id)
          : CloudX.isInterstitialReady(adUnitId: id);
    }
    return rewarded
        ? ATRewardedManager.rewardedVideoReady(placementID: id)
        : ATInterstitialManager.hasInterstitialAdReady(placementID: id);
  }

  Future<void> _dispatchShow(_AdShowRequest request, PSPigAdModel ad) async {
    final id = ad.ad_identifer;
    final rewarded = ad.type == "reward";
    final showRequestId = _usesAndroidBridge ? request.id : null;
    try {
      if (ad.source == "cloudx") {
        if (_usesAndroidBridge) {
          await _cloudXBridge.invokeMethod<void>('show', {
            ..._cloudXPlacement(ad),
            'requestId': request.id,
          });
        } else if (rewarded) {
          CloudX.showRewarded(adUnitId: id);
        } else {
          CloudX.showInterstitial(adUnitId: id);
        }
      } else if (rewarded) {
        await ATRewardedManager.showRewardedVideo(
          placementID: id,
          showRequestId: showRequestId,
        );
      } else {
        await ATInterstitialManager.showInterstitialAd(
          placementID: id,
          showRequestId: showRequestId,
        );
      }
    } catch (error) {
      "$runtimeType SDK show dispatch failed: $error".log();
      final details = error is PlatformException ? error.details : null;
      _finishShow(
        request,
        failure: _AdShowFailure.fromNative(
          error is PlatformException
              ? error.message ?? 'ad_show_dispatch_error'
              : 'ad_show_dispatch_error',
          details is Map ? details : const {},
        ),
      );
    }
  }

  Map<String, Object> _cloudXPlacement(PSPigAdModel ad) => {
    'adUnitId': ad.ad_identifer,
    'rewarded': ad.type == 'reward',
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background = state != AppLifecycleState.resumed;
    if (_inBackground == background) return;
    _inBackground = background;
    final request = _activeShow;
    if (request == null) return;
    if (background) {
      final started = request.watchdogStarted;
      if (started != null) {
        request.watchdogRemaining =
            request.watchdogRemaining! - (_watchdogNow - started);
        request.watchdogStarted = null;
      }
      _showWatchdog?.cancel();
      _showWatchdog = null;
    } else {
      _resumeShowWatchdog(request);
    }
  }

  void _resetShowWatchdog(_AdShowRequest request, Duration duration) {
    _showWatchdog?.cancel();
    _showWatchdog = null;
    request.watchdogRemaining = duration;
    request.watchdogStarted = null;
    _resumeShowWatchdog(request);
  }

  void _resumeShowWatchdog(_AdShowRequest request) {
    final remaining = request.watchdogRemaining;
    if (_inBackground || remaining == null || _showWatchdog != null) return;
    request.watchdogStarted = _watchdogNow;
    _showWatchdog = Timer(remaining, () {
      if (!identical(_activeShow, request)) return;
      if (!_usesAndroidBridge) {
        final ad = request.ad!;
        _untrackedTimedOutUnits.add((ad.ad_identifer, ad.source, ad.type));
      }
      _finishShow(
        request,
        failure: request.displayedAt == null
            ? const _AdShowFailure('ad_display_timeout')
            : const _AdShowFailure('ad_close_timeout'),
      );
    });
  }

  bool _releaseShow(_AdShowRequest request) {
    if (!identical(_activeShow, request)) return false;
    _showWatchdog?.cancel();
    _showWatchdog = null;
    _activeShow = null;
    return true;
  }

  void _reportShowFailure(
    _AdShowRequest request,
    String reason, {
    String stage = 'display',
    PSPigAdModel? candidate,
    String? errorCode,
    String? platformCode,
  }) {
    final ad = request.ad ?? candidate;
    ps_event_fire("nskdh_ad_impression_fail", {
      "ad_pos_id": request.placeId,
      "reason": reason,
      'ad_show_request_id': request.id,
      'ad_failure_stage': stage,
      if (errorCode != null) 'ad_error_code': errorCode,
      if (platformCode != null) 'ad_platform_error_code': platformCode,
      if (ad != null) ...{
        'ad_code_id': ad.ad_identifer,
        'ad_format': ad.getTypeToServer(),
        'ad_source_client': ad.source,
      },
    });
  }

  void _finishShow(_AdShowRequest request, {_AdShowFailure? failure}) {
    if (!_releaseShow(request)) return;
    final ad = request.ad!;
    if (failure == null) {
      final closedAt = DateTime.now();
      _nextNativeShowAt = _watchdogNow + _closeGrace;
      _savedTime = closedAt;
      ps_event_fire("nskdh_ad_imp_close", {
        "ad_pos_id": request.placeId,
        "msg": "impsus",
        "ad_format": ad.getTypeToServer(),
        "ad_code_id": ad.ad_identifer,
        'ad_show_request_id': request.id,
      });
      if (ad.type == "reward") {
        unawaited(
          _recordRewardClose(closedAt.difference(request.displayedAt!)),
        );
      }
    } else {
      final overlap = failure.isOverlap(cloudX: ad.source == 'cloudx');
      if (overlap) _nextNativeShowAt = _watchdogNow + _overlapGrace;
      _reportShowFailure(
        request,
        failure.reason,
        stage: overlap ? 'sdk_overlap' : 'display',
        errorCode: failure.code,
        platformCode: failure.platformCode,
      );
    }
    if (_usesAndroidBridge && ad.source == 'cloudx') {
      unawaited(_releaseCloudXShow(request.id));
    }
    _reloadAd(ad);
    if (request.context.mounted) request.onClosed(failure == null);
  }

  Future<void> _releaseCloudXShow(String requestId) async {
    try {
      await _cloudXBridge.invokeMethod<void>('release', {
        'requestId': requestId,
      });
    } catch (error) {
      '$runtimeType CloudX show release failed: $error'.log();
    }
  }

  void _reloadAd(PSPigAdModel ad) {
    final index = _ads.indexWhere(
      (item) =>
          item.ad_identifer == ad.ad_identifer &&
          item.source == ad.source &&
          item.type == ad.type,
    );
    if (index == -1) return;
    _ads[index].status = 0;
    _requestAd(defaultIndex: [index]);
  }

  _AdShowRequest? _matchingShow(
    String adId,
    String source,
    String type,
    Object? requestId,
  ) {
    final request = _activeShow;
    final ad = request?.ad;
    if (request == null ||
        ad == null ||
        (_usesAndroidBridge && request.id != requestId) ||
        ad.ad_identifer != adId ||
        ad.source != source ||
        ad.type != type) {
      return null;
    }
    return request;
  }

  _AdShowRequest? _acceptDisplay(
    String adId,
    String source,
    String type,
    Object? requestId,
  ) {
    final request = _matchingShow(adId, source, type, requestId);
    if (request == null || request.displayedAt != null) return null;
    request.displayedAt = DateTime.now();
    _resetShowWatchdog(request, _closeTimeout);
    return request;
  }

  void adImpression(Map extMap) async {
    'extMap1=$extMap'.log();
    double ecpms = extMap['publisher_revenue'] ?? 0.0;
    String adunit_format = extMap['adunit_format'] ?? '';
    ps_ad_fire({
      "strange": ecpms * 1000000,
      "shiv": (extMap["network_name"] as String?)?.toLowerCase(),
      "pothole": 'topon_sdk',
      "pharmacy": extMap['adunit_id'],
      "lenin": quizAdPlaceID,
      "buckskin": adunit_format.contains('Rewarded') ? 'rv' : 'int',
    });
    adRevenues(ecpms);
    // to sdk
    AdjustAdRevenue adjustAdRevenue = AdjustAdRevenue('topon_sdk');
    adjustAdRevenue.adRevenueNetwork = extMap["network_name"];
    adjustAdRevenue.setRevenue(ecpms, "USD");
    adjustAdRevenue.adRevenuePlacement = quizAdPlaceID;
    adjustAdRevenue.adRevenueUnit = extMap['adunit_id'];
    Adjust.trackAdRevenue(adjustAdRevenue);
    PSFacebookAnalytics.logPurchase(ecpms, "USD");
  }

  void _cloudXImpression(CloudXAd cloudxAd, _AdShowRequest request) async {
    double ecpms = cloudxAd.revenue;
    ps_ad_fire({
      "strange": ecpms * 1000000,
      "shiv": cloudxAd.networkName.toLowerCase(),
      "pothole": 'cloudx_sdk',
      "pharmacy": cloudxAd.adUnitId,
      "lenin": request.placeId,
      "buckskin": request.ad!.getTypeToServer(),
    });
    adRevenues(ecpms);
    // to sdk
    AdjustAdRevenue adjustAdRevenue = AdjustAdRevenue('publisher_sdk');
    adjustAdRevenue.adRevenueNetwork = cloudxAd.networkName;
    adjustAdRevenue.setRevenue(ecpms, "USD");
    adjustAdRevenue.adRevenuePlacement = request.placeId;
    adjustAdRevenue.adRevenueUnit = cloudxAd.adUnitId;
    Adjust.trackAdRevenue(adjustAdRevenue);
    PSFacebookAnalytics.logPurchase(ecpms, "USD");
  }

  // 显示失败弹框
  showfaildDiolog(BuildContext context) async {
    // 无网络
    bool isConnected = await NetworkUtils.isConnected();
    if (!context.mounted) return;
    if (isConnected) {
      print("有网加载失败");
      context.tipShow(PSPopTipsToolDialog(adStatus: .adLoadfaild));
    } else {
      context.tipShow(PSPopTipsToolDialog(adStatus: .notWifi));
      print("设备无网络连接");
    }
  }

  void adShowed() async {
    _adShowed += 1;

    "$runtimeType ad show times $_adShowed".log();
    await PSLocalProvider.instance.updateint(
      PSLocalProvider.instance.ps_ad_show_numberName,
      PSLocalProvider.instance.ps_ad_show_number + 1,
    );
    await PSLocalProvider.instance.updateint(
      PSLocalProvider.instance.ps_ad_all_numberName,
      PSLocalProvider.instance.ps_ad_all_number + 1,
    );
    if (PSLocalProvider.instance.ps_ad_show_number % 5 == 0 &&
        PSLocalProvider.instance.ps_ad_show_number > 0) {
      ps_event_fire("cash_ad_detail", {
        "ad_from": PSLocalProvider.instance.ps_ad_show_number ?? "",
      });
    }

    update();
  }

  void adClicked() async {
    _adClicked += 1;

    update();
  }

  int getAdShowCount() {
    return _adShowed;
  }

  void adRevenues(double revenue) {
    _adRevenues += revenue;
    update();
  }

  update() async {}
}

extension AdServiceExtension on PSPigAds {
  void _requestAd({List<int>? defaultIndex}) {
    for (int i = 0; i < _ads.length; i++) {
      if (defaultIndex != null && !defaultIndex.contains(i)) {
        continue;
      }
      final ad = _ads[i];
      final adID = ad.ad_identifer;
      if (ad.status != 0 ||
          adID.isEmpty ||
          (ad.type != 'interstitial' && ad.type != 'reward') ||
          _matchingShow(adID, ad.source, ad.type, _activeShow?.id) != null ||
          _loadAttempts.containsKey(adID) ||
          _loadRetryTimers.containsKey(adID)) {
        continue;
      }

      final attempt = _AdLoadAttempt(ad);
      _loadAttempts[adID] = attempt;
      ps_event_fire("ad_request", {
        "ad_code_id": adID,
        "ad_format": ad.type,
        "ad_source_client": ad.source,
      });
      "$runtimeType ad requesting [start], type = ${ad.type}, source = ${ad.source}, id = $adID"
          .log();
      unawaited(_dispatchLoad(attempt));
    }
  }

  Future<void> _dispatchLoad(_AdLoadAttempt attempt) async {
    final ad = attempt.ad;
    final adID = ad.ad_identifer;
    final rewarded = ad.type == 'reward';
    try {
      if (ad.source == 'cloudx') {
        if (_usesAndroidBridge) {
          await PSPigAds._cloudXBridge.invokeMethod<void>('load', {
            ..._cloudXPlacement(ad),
            'tags': _PSPigAdModel?.groupIds ?? const <String>[],
          });
        } else if (rewarded) {
          CloudX.loadRewarded(adUnitId: adID);
        } else {
          CloudX.loadInterstitial(adUnitId: adID);
        }
      } else if (rewarded) {
        await ATRewardedManager.loadRewardedVideo(
          placementID: adID,
          extraMap: {},
        );
      } else {
        await ATInterstitialManager.loadInterstitialAd(
          placementID: adID,
          extraMap: {},
        );
      }
    } catch (error) {
      if (identical(_loadAttempts[adID], attempt)) {
        _adDidLoadFailed(adID, error.toString(), ad.source, ad.type);
      }
    }
  }

  int _findLoadIndex(String adID, String source, String type) =>
      _ads.indexWhere(
        (ad) =>
            ad.ad_identifer == adID && ad.source == source && ad.type == type,
      );

  bool _prepareRequest() {
    if (_PSPigAdModel == null) {
      "$runtimeType request ad start,but ad model empty...".log();
      return false;
    }

    addAds(_PSPigAdModel!.nskdh_int);
    addAds(_PSPigAdModel!.nskdh_rv);
    if (_ads.isEmpty) {
      "$runtimeType request ad start,but datasource model empty...".log();
      return false;
    }

    if (!_pigAdDelegateCreated) {
      _createListener();
    }
    return true;
  }

  void _createListener() {
    _toponIntEvents = _toponIntListener();
    _toponRvEvents = _toponRvListener();
    if (_usesAndroidBridge) {
      PSPigAds._cloudXBridge.setMethodCallHandler(_onAndroidCloudXEvent);
    } else {
      _cloudxIntListener();
      _cloudxRvListener();
    }
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _inBackground =
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused;
    binding.addObserver(this);
    _pigAdDelegateCreated = true;
  }

  StreamSubscription<ATInterstitialResponse> _toponIntListener() {
    final listener = _toponListener ?? ATListenerManager;
    return listener.interstitialEventHandler.listen((value) {
      switch (value.interstatus) {
        case InterstitialStatus.interstitialAdFailToLoadAD:
          _adDidLoadFailed(
            value.placementID,
            value.requestMessage,
            'topon',
            'interstitial',
          );
          break;
        // interstitial load finish
        case InterstitialStatus.interstitialAdDidFinishLoading:
          _adDidFinishLoad(
            value.placementID,
            'topon',
            'interstitial',
            revenue: value.extraMap['publisher_revenue'],
            readValidAds: () => ATInterstitialManager.getInterstitialValidAds(
              placementID: value.placementID,
            ),
          );
          break;
        // interstitial play start, some AD platforms have this callback.
        case InterstitialStatus.interstitialAdDidStartPlaying:
          break;
        // interstitial play end, some AD platforms have this callback.
        case InterstitialStatus.interstitialAdDidEndPlaying:
          break;
        // interstitial play fail, some AD platforms have this callback.
        case InterstitialStatus.interstitialDidFailToPlayVideo:
        case InterstitialStatus.interstitialFailedToShow:
          _adDidDisplayedError(
            value.placementID,
            'topon',
            'interstitial',
            _AdShowFailure.fromNative(value.requestMessage, value.extraMap),
            requestId: value.extraMap['showRequestId'],
          );
          break;
        // interstitial show succeed
        case InterstitialStatus.interstitialDidShowSucceed:
          _toponDisplayed(value.placementID, 'interstitial', value.extraMap);
          break;
        // interstitial clicked
        case InterstitialStatus.interstitialAdDidClick:
          if (_matchingShow(
                value.placementID,
                'topon',
                'interstitial',
                value.extraMap['showRequestId'],
              ) !=
              null) {
            adClicked();
          }
          break;
        // Deeplink
        case InterstitialStatus.interstitialAdDidDeepLink:
          break;
        // interstitial closed
        case InterstitialStatus.interstitialAdDidClose:
          _adDidHidden(
            value.placementID,
            'topon',
            'interstitial',
            requestId: value.extraMap['showRequestId'],
          );
          break;

        case InterstitialStatus.interstitialUnknown:
          break;
        case InterstitialStatus.interstitialAdDidMultipleLoaded:
        case InterstitialStatus.interstitialAdDidAdSourceBiddingAttempt:
          break;
        case InterstitialStatus.interstitialAdDidAdSourceBiddingFilled:
          break;
        case InterstitialStatus.interstitialAdDidAdSourceBiddingFail:
          break;
        case InterstitialStatus.interstitialAdDidAdSourceAttempt:
          break;
        case InterstitialStatus.interstitialAdDidAdSourceLoadFilled:
          break;
        case InterstitialStatus.interstitialAdDidAdSourceLoadFail:
          break;
      }
    });
  }

  StreamSubscription<ATRewardResponse> _toponRvListener() {
    final listener = _toponListener ?? ATListenerManager;
    return listener.rewardedVideoEventHandler.listen((value) {
      switch (value.rewardStatus) {
        // ad load fail
        case RewardedStatus.rewardedVideoDidFailToLoad:
          _adDidLoadFailed(
            value.placementID,
            value.requestMessage,
            'topon',
            'reward',
          );
          break;
        // ad load finish
        case RewardedStatus.rewardedVideoDidFinishLoading:
          _adDidFinishLoad(
            value.placementID,
            'topon',
            'reward',
            readValidAds: () => ATRewardedManager.getRewardedVideoValidAds(
              placementID: value.placementID,
            ),
          );
          break;
        // ad video start play
        case RewardedStatus.rewardedVideoDidStartPlaying:
          _toponDisplayed(value.placementID, 'reward', value.extraMap);
          break;
        // ad video start end
        case RewardedStatus.rewardedVideoDidEndPlaying:
          break;
        // ad video fail to play
        case RewardedStatus.rewardedVideoDidFailToPlay:
          _adDidDisplayedError(
            value.placementID,
            'topon',
            'reward',
            _AdShowFailure.fromNative(value.requestMessage, value.extraMap),
            requestId: value.extraMap['showRequestId'],
          );
          break;
        // The rewarded is successful, it is recommended to issue the reward in this callback
        case RewardedStatus.rewardedVideoDidRewardSuccess:
          break;
        // ad video clicked
        case RewardedStatus.rewardedVideoDidClick:
          if (_matchingShow(
                value.placementID,
                'topon',
                'reward',
                value.extraMap['showRequestId'],
              ) !=
              null) {
            adClicked();
          }
          break;
        //Deeplink
        case RewardedStatus.rewardedVideoDidDeepLink:
          break;
        case RewardedStatus.rewardedVideoDidClose:
          _adDidHidden(
            value.placementID,
            'topon',
            'reward',
            requestId: value.extraMap['showRequestId'],
          );
          break;
        case RewardedStatus.rewardedVideoDidAgainStartPlaying:
          break;
        // ad video again play end(only TT)
        case RewardedStatus.rewardedVideoDidAgainEndPlaying:
          break;
        // ad video again fail to play(only TT)
        case RewardedStatus.rewardedVideoDidAgainFailToPlay:
          break;
        // ad video again rewarded success(only TT)
        case RewardedStatus.rewardedVideoDidAgainRewardSuccess:
          break;
        // ad video again clicked(only TT)
        case RewardedStatus.rewardedVideoDidAgainClick:
        case RewardedStatus.rewardedVideoUnknown:
          break;
        case RewardedStatus.rewardedVideoDidMultipleLoaded:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceBiddingAttempt:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceBiddingFilled:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceBiddingFail:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceAttempt:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceLoadFilled:
          break;
        case RewardedStatus.rewardedVideoDidAdSourceLoadFail:
          break;
      }
    });
  }

  Future<void> _onAndroidCloudXEvent(MethodCall call) async {
    final data = call.arguments;
    if (data is! Map || data['adUnitId'] is! String) return;
    final adId = data['adUnitId'] as String;
    final type = data['rewarded'] == true ? 'reward' : 'interstitial';
    final requestId = data['requestId'];
    switch (call.method) {
      case 'loaded':
        await _adDidFinishLoad(adId, 'cloudx', type, revenue: data['revenue']);
      case 'loadFailed':
        _adDidLoadFailed(
          adId,
          data['error'] as String? ?? 'cloudx_load_failed',
          'cloudx',
          type,
        );
      case 'displayed':
        _cloudxDisplayed(CloudXAd.fromMap(data), type, requestId: requestId);
      case 'closed':
        _adDidHidden(adId, 'cloudx', type, requestId: requestId);
      case 'displayFailed':
        _adDidDisplayedError(
          adId,
          'cloudx',
          type,
          _AdShowFailure.fromNative(data['error'] as String? ?? '', data),
          requestId: requestId,
        );
    }
  }

  void _cloudxIntListener() {
    CloudX.setInterstitialListener(
      CloudXInterstitialListener(
        onAdLoaded: (ad) {
          _adDidFinishLoad(
            ad.adUnitId,
            'cloudx',
            'interstitial',
            revenue: ad.revenue,
          );
        },
        onAdLoadFailed: (adUnitId, error) {
          _adDidLoadFailed(adUnitId, error.message, 'cloudx', 'interstitial');
        },
        onAdDisplayed: (ad) {
          _cloudxDisplayed(ad, 'interstitial');
        },
        onAdDisplayFailed: (ad, error) {
          _adDidDisplayedError(
            ad.adUnitId,
            'cloudx',
            'interstitial',
            _AdShowFailure(
              error.message,
              code: error.code.toString(),
              platformCode: error.codeName,
            ),
          );
        },
        onAdHidden: (ad) {
          _adDidHidden(ad.adUnitId, 'cloudx', 'interstitial');
        },
        onAdClicked: (ad) {},
        onAdRevenuePaid: (ad) {},
      ),
    );
  }

  void _cloudxRvListener() {
    CloudX.setRewardedListener(
      CloudXRewardedListener(
        onAdLoaded: (ad) {
          _adDidFinishLoad(
            ad.adUnitId,
            'cloudx',
            'reward',
            revenue: ad.revenue,
          );
        },
        onAdLoadFailed: (adUnitId, error) {
          _adDidLoadFailed(adUnitId, error.message, 'cloudx', 'reward');
        },
        onAdDisplayed: (ad) {
          _cloudxDisplayed(ad, 'reward');
        },
        onAdDisplayFailed: (ad, error) {
          _adDidDisplayedError(
            ad.adUnitId,
            'cloudx',
            'reward',
            _AdShowFailure(
              error.message,
              code: error.code.toString(),
              platformCode: error.codeName,
            ),
          );
        },
        onAdHidden: (ad) {
          _adDidHidden(ad.adUnitId, 'cloudx', 'reward');
        },
        onAdClicked: (ad) {},
        onAdRevenuePaid: (ad) {},
        onAdReceivedReward: (ad, reward) {},
      ),
    );
  }

  Future<void> _adDidFinishLoad(
    String adID,
    String source,
    String type, {
    Object? revenue,
    Future<String> Function()? readValidAds,
  }) async {
    final index = _findLoadIndex(adID, source, type);
    if (index == -1) return;
    final attempt = _loadAttempts[adID] ?? _AdLoadAttempt(_ads[index]);
    if (_ads[index].status != 0 ||
        attempt.succeeded ||
        !attempt.matches(source, type)) {
      return;
    }

    attempt.succeeded = true;
    _loadAttempts[adID] = attempt;
    _loadFailures.remove(adID);
    _loadRetryTimers.remove(adID)?.cancel();
    var ecpm = revenue is num ? revenue.toDouble() : 0.0;
    if (readValidAds != null) {
      try {
        final info = json.decode(await readValidAds()) as List;
        final validRevenue = info.isEmpty
            ? null
            : info.first['publisher_revenue'];
        if (validRevenue is num) ecpm = validRevenue.toDouble();
      } catch (error) {
        "$runtimeType read TopOn ad info failed: $error".log();
      }
    }

    if (!identical(_loadAttempts[adID], attempt)) return;
    _loadAttempts.remove(adID);
    final currentIndex = _findLoadIndex(adID, source, type);
    if (currentIndex == -1) return;
    final ad = _ads[currentIndex];
    ad.status = 1;
    ad.ecpm = ecpm;
    ad.networkName = source;
    ad.sdk = '${source}_sdk';
    "$runtimeType ad did load success [$source] type = $type id = $adID ecpm = ${ad.ecpm}"
        .log();
    ps_event_fire("nskdh_ad_return", {
      "ad_code_id": adID,
      "ad_format": ad.getTypeToServer(),
      "ad_source_client": source,
      "nskdh_ad_request_time": Random().nextInt(4),
    });
  }

  void _adDidLoadFailed(
    String adID,
    String reason,
    String source,
    String type,
  ) {
    final attempt = _loadAttempts[adID];
    if (attempt == null ||
        attempt.succeeded ||
        !attempt.matches(source, type)) {
      return;
    }
    _loadAttempts.remove(adID);
    final intervals = PSPigAds._loadRetrySeconds;
    final failures = min((_loadFailures[adID] ?? 0) + 1, intervals.length);
    _loadFailures[adID] = failures;
    final delay = Duration(seconds: intervals[failures - 1]);
    _loadRetryTimers[adID] = Timer(delay, () {
      _loadRetryTimers.remove(adID);
      final index = _ads.indexWhere(
        (ad) => ad.ad_identifer == adID && ad.status == 0,
      );
      if (index != -1) _requestAd(defaultIndex: [index]);
    });
    ps_event_fire("nskdh_ad_return_fail", {
      "ad_code_id": adID,
      if (quizAdPlaceID case final place?) "ad_pos_id": place,
      "ad_format": attempt.ad.getTypeToServer(),
      "ad_source_client": source,
      "reason": reason,
    });
  }

  void _toponDisplayed(String adId, String type, Map extraMap) {
    final request = _acceptDisplay(
      adId,
      'topon',
      type,
      extraMap['showRequestId'],
    );
    if (request == null) return;
    final segmentId = extraMap['segment_id'];
    final abTestId = extraMap['abtest_id'];
    // 比价时激励入口可能展示插屏，以实际展示回调的类型区分实验组。
    final abTestKey = type == 'reward'
        ? 'topon_ABTestId_rv'
        : 'topon_ABTestId_int';
    final properties = <String, String?>{
      if (segmentId is int) 'topon_SegmentId': segmentId.toString(),
      if (abTestId is int)
        abTestKey: abTestId.toString()
      else if (abTestId is String)
        abTestKey: abTestId.trim().isEmpty ? null : abTestId,
    };
    unawaited(PSUserProperties.set(properties));
    for (final entry in properties.entries) {
      final value = entry.value;
      if (value != null && value.trim().isNotEmpty) {
        unawaited(ps_user_event_fire(entry.key, value));
      }
    }
    adImpression(extraMap);
    _adDidDisplayed(request);
    if (type == 'reward') setTxProgress();
  }

  void _cloudxDisplayed(CloudXAd ad, String type, {Object? requestId}) {
    final request = _acceptDisplay(ad.adUnitId, 'cloudx', type, requestId);
    if (request == null) return;
    _cloudXImpression(ad, request);
    _adDidDisplayed(request);
    if (type == 'reward') setTxProgress();
  }

  Future<void> _adDidDisplayed(_AdShowRequest request) async {
    final ad = request.ad!;
    final previousClose = _savedTime;
    await PSLocalProvider.instance.updateint(
      PSLocalProvider.instance.ps_ad_show_indexName,
      PSLocalProvider.instance.ps_ad_show_index + 1,
    );
    await PSLocalProvider.instance.updateint(
      PSLocalProvider.instance.ps_ad_all_numberName,
      PSLocalProvider.instance.ps_ad_all_number + 1,
    );
    // 广告显示
    await PSLocalProvider.instance.updateint(
      PSLocalProvider.instance.ps_ad_show_numberName,
      PSLocalProvider.instance.ps_ad_show_number + 1,
    );

    if (ad.type == "reward") {
      await PSLocalProvider.instance.updateint(
        PSLocalProvider.instance.ps_ad_reawrd_all_numberName,
        PSLocalProvider.instance.ps_ad_reawrd_all_number + 1,
      );
      // 判断两次播放间隔小于30s
      if (previousClose != null &&
          request.displayedAt!.difference(previousClose).inSeconds <
              PSFKManger().fkModel.behavior.ad_short_show.duration) {
        // 添加次数
        await PSLocalProvider.instance.updateint(
          PSLocalProvider.instance.ps_ad_short_show_numberName,
          PSLocalProvider.instance.ps_ad_short_show_number + 1,
        );
        // 大于等于次数被风控
        'PSFKManger().fkModel.behavior.ad_short_show.value=${PSFKManger().fkModel.behavior.ad_short_show.value}'
            .log();
        'WUUserHelpers().wu_ad_short_show_number=${PSLocalProvider.instance.ps_ad_short_show_number}'
            .log();
        if (PSFKManger().fkModel.behavior.ad_short_show.value <=
            PSLocalProvider.instance.ps_ad_short_show_number) {
          ps_event_fire('risk_chance', {'risk_from': 'ad_short_show'});
          await PSLocalProvider.instance.updateBool(
            PSLocalProvider.instance.ps_fk_ad_short_showName,
            true,
          );
        }
      }
    }

    "$runtimeType ad did display success [${ad.source}] type = ${ad.type} id = ${ad.ad_identifer}"
        .log();

    adShowed();
  }

  Future<void> setTxProgress() async {
    if (PSLocalProvider.instance.ps_tx_task_index == 2 ||
        PSLocalProvider.instance.ps_tx_task_index == 5 ||
        PSLocalProvider.instance.ps_tx_task_index == 8) {
      await PSLocalProvider.instance.updateint(
        PSLocalProvider.instance.ps_tx_bubble_indexName,
        PSLocalProvider.instance.ps_tx_bubble_index + 1,
      );
      Future.delayed(Duration(milliseconds: 50), () async {
        PSPigCashNotificationService.sendToQuizProgressNotification(0);
        'PSLocalProvider.instance.ps_tx_bubble_index=${PSLocalProvider.instance.ps_tx_bubble_index}'
            .log();
        'PSLocalProvider.instance.ps_tx_task_index=${PSLocalProvider.instance.ps_tx_task_index}'
            .log();
        if (PSLocalProvider.instance.ps_tx_bubble_index >=
            PSNumberHelpers()
                .intModel!
                .tixianTask[PSLocalProvider.instance.ps_tx_task_index]
                .data) {
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_quiz_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_wheel_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_bubble_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_task_indexName,
            PSLocalProvider.instance.ps_tx_task_index + 1,
          );
          Future.delayed(Duration(milliseconds: 50), () async {
            PSPigCashNotificationService.sendToQuizProgressNotification(0);
          });
        }
      });
      // 重置任务
      Future.delayed(Duration(milliseconds: 100), () async {
        if (PSLocalProvider.instance.ps_tx_task_index + 1 >=
            PSNumberHelpers().intModel!.tixianTask.length) {
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_quiz_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_wheel_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_bubble_indexName,
            0,
          );
          await PSLocalProvider.instance.updateint(
            PSLocalProvider.instance.ps_tx_task_indexName,
            0,
          );
          Future.delayed(Duration(milliseconds: 50), () async {
            PSPigCashNotificationService.sendToQuizProgressNotification(0);
          });
        }
      });
    }
    ;
  }

  void _adDidHidden(
    String adId,
    String source,
    String type, {
    Object? requestId,
  }) {
    final request = _matchingShow(adId, source, type, requestId);
    final hadTimeout = _untrackedTimedOutUnits.remove((adId, source, type));
    if (request == null) return;
    // A late close can reach the same unit before a retried ad starts.
    if (hadTimeout && request.displayedAt == null) return;
    _finishShow(
      request,
      failure: request.displayedAt == null
          ? const _AdShowFailure('ad_closed_before_display')
          : null,
    );
  }

  Future<void> _recordRewardClose(Duration playbackDuration) async {
    final policy = PSFKManger().fkModel.behavior.ad_short_close;
    if (playbackDuration.inSeconds >= policy.duration) return;
    try {
      final provider = PSLocalProvider.instance;
      await provider.updateint(
        provider.ps_ad_short_close_numberName,
        provider.ps_ad_short_close_number + 1,
      );
      if (policy.value <= provider.ps_ad_short_close_number) {
        ps_event_fire('risk_chance', {'risk_from': 'ad_short_close'});
        await provider.updateBool(provider.ps_fk_ad_short_closeName, true);
      }
    } catch (error) {
      "$runtimeType could not record reward ad close: $error".log();
    }
  }

  void _adDidDisplayedError(
    String adId,
    String source,
    String type,
    _AdShowFailure failure, {
    Object? requestId,
  }) {
    final request = _matchingShow(adId, source, type, requestId);
    if (request == null) return;
    _finishShow(request, failure: failure);
  }

  bool findTag(List<PSAdModellist> data, String adID) {
    bool finded = false;
    for (int i = 0; i < data.length; i++) {
      if (data[i].twbvgilf == adID) {
        finded = true;
        break;
      }
    }
    return finded;
  }

  bool someAdIsShowing() => _activeShow != null;
}

class NetworkUtils {
  /// 检查当前是否有网络连接（移动数据或Wi-Fi）
  static Future<bool> isConnected() async {
    // 获取当前网络状态
    final connectivityResult = await (Connectivity().checkConnectivity());

    // 判断是否有网络连接
    if (connectivityResult == ConnectivityResult.mobile ||
        connectivityResult == ConnectivityResult.wifi) {
      return true; // 有移动数据或Wi-Fi连接
    }

    return false; // 无网络连接
  }

  /// 监听网络状态变化
  static Stream<ConnectivityResult> getNetworkChanges() {
    return Connectivity().onConnectivityChanged;
  }
}
