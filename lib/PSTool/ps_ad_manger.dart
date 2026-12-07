import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:adjust_sdk/adjust.dart';
import 'package:adjust_sdk/adjust_ad_revenue.dart';
import 'package:cloudx_flutter/cloudx.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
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

Map<String, dynamic> ps_defaultAdConfig = {
  "jcyduijc": 100,
  "ewmgvdvf": 100,
  "nskdh_switch": false,
  "nskdh_int": [
    {
      "twbvgilf": "RkSzTiOwTNdhj1D0j6DEt",
      "gjqlbdeg": "cloudx",
      "ntuoinuo": "interstitial",
      "mtnbnrsg": 3000
    }
  ],
  "nskdh_rv": [
    {
      "twbvgilf": "A3Gn8KPt7kvgFcdhFujFE",
      "gjqlbdeg": "cloudx",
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
  _AdShowRequest(this.context, this.placeId, this.onClosed);

  final BuildContext context;
  final String placeId;
  final Function(bool) onClosed;
  PSPigAdModel? ad;
  DateTime? displayedAt;
}

class PSPigAds with WidgetsBindingObserver {
  static final PSPigAds _instance = PSPigAds._internal();

  factory PSPigAds() {
    return _instance;
  }

  PSPigAds._internal();

  PSAdModel? _PSPigAdModel;

  PSAdModel? psPigAdModel = PSAdModel.fromJson(ps_defaultAdConfig);

  bool _pigAdDelegateCreated = false;

  bool init_suc = false;

  static const _readinessTimeout = Duration(seconds: 10);
  static const _displayTimeout = Duration(seconds: 30);
  static const _closeTimeout = Duration(minutes: 2);

  _AdShowRequest? _activeShow;
  Timer? _showWatchdog;
  bool _inBackground = false;
  final _timedOutUnits = <(String, String, String)>{};
  String? get quizAdPlaceID => _activeShow?.placeId;
  bool get is_showAd => someAdIsShowing();

  // 保存上次播放广告时间
  DateTime? _savedTime = DateTime.now();
  DateTime int_start = DateTime.now();

  DateTime read_start = DateTime.now();

  int _adShowed = 0;
  int _adClicked = 0;
  int adShowedToday = 0;
  double _adRevenues = 0.0;

  List<PSPigAdModel> _ads = [];
  // 测试打开，上线关闭
  final bool skipAd = false;

  Future<void> init({PSAdModel? inputAd}) async {
    _ads = [];
    "$runtimeType init ad json,remote value is $inputAd".log();
    try {
      _PSPigAdModel = inputAd ?? psPigAdModel;
      _getCacheData();

      if (!_prepareRequest()) {
        return;
      }
      _requestAd();
    } catch (error) {
      "$runtimeType init ad error $error".log();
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

    final request = _AdShowRequest(context, placeID, adDidClosed);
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
    ps_event_fire('nskdh_ad_chance', {"ad_pos_id": placeID});
    final index = _findShowIndex(type, compare);
    if (index == -1) {
      _releaseShow(request);
      _reportShowFailure(request, 'notPrepared');
      if (showDialog) showfaildDiolog(context);
      _requestAd(defaultIndex: _findNotRequestingAds(type));
      onCacheResponse(false);
      return;
    }

    final ad = _ads[index];
    var failure = 'notPrepared';
    var ready = false;
    try {
      ready = await _isAdReady(ad).timeout(_readinessTimeout);
    } on TimeoutException {
      failure = 'ad_readiness_timeout';
    } catch (error) {
      failure = 'ad_readiness_error';
      "$runtimeType ad readiness check failed: $error".log();
    }

    // Remote config can replace the cached ads during the readiness check.
    if (!context.mounted || _inBackground) {
      _releaseShow(request);
      if (context.mounted) onCacheResponse(false);
      return;
    }
    if (!ready || !_ads.contains(ad)) {
      _releaseShow(request);
      _reloadAd(ad);
      _reportShowFailure(request, failure);
      onCacheResponse(false);
      return;
    }

    request.ad = ad;
    ad.status = 2;
    _armShowWatchdog(request);
    "$runtimeType show ad [$placeID], type=${ad.type}, id=${ad.ad_identifer}"
        .log();
    unawaited(_dispatchShow(request, ad));
  }

  int _findShowIndex(String adType, bool compare) {
    int showIndex = -1;
    double bestEcpm = double.negativeInfinity;

    for (int i = 0; i < _ads.length; i++) {
      final ad = _ads[i];

      // 必须是已缓存广告
      if (ad.status != 1) continue;

      // 非 compare 模式：只选指定类型
      if (!compare && ad.type != adType) continue;

      // compare 模式下：reward 场景允许跨类型比较
      if (compare && adType != "reward" && ad.type != adType) continue;

      if (ad.ecpm > bestEcpm) {
        bestEcpm = ad.ecpm;
        showIndex = i;
      }
    }

    return showIndex;
  }

  List<int> _findNotRequestingAds(String adType) {
    final result = <int>[];
    for (int i = 0; i < _ads.length; i++) {
      if (_ads[i].status == 0 && _ads[i].type == adType) {
        result.add(i);
      }
    }
    return result;
  }

  Future<bool> _isAdReady(PSPigAdModel ad) {
    final id = ad.ad_identifer;
    final rewarded = ad.type == "reward";
    if (ad.source == "cloudx") {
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
    try {
      if (ad.source == "cloudx") {
        if (rewarded) {
          CloudX.showRewarded(adUnitId: id);
        } else {
          CloudX.showInterstitial(adUnitId: id);
        }
      } else if (rewarded) {
        await ATRewardedManager.showRewardedVideo(placementID: id);
      } else {
        await ATInterstitialManager.showInterstitialAd(placementID: id);
      }
    } catch (error) {
      "$runtimeType SDK show dispatch failed: $error".log();
      _finishShow(request, failure: 'ad_show_dispatch_error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive) {
      if (!_inBackground) return;
      _inBackground = false;
      final request = _activeShow;
      if (request != null && request.ad != null) _armShowWatchdog(request);
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _inBackground = true;
      _showWatchdog?.cancel();
    }
  }

  void _armShowWatchdog(_AdShowRequest request) {
    _showWatchdog?.cancel();
    if (_inBackground) return;
    final ad = request.ad!;
    final hasDisplayed = request.displayedAt != null;
    _showWatchdog = Timer(hasDisplayed ? _closeTimeout : _displayTimeout, () {
      if (!identical(_activeShow, request)) return;
      _timedOutUnits.add((ad.ad_identifer, ad.source, ad.type));
      _finishShow(
        request,
        failure: hasDisplayed ? 'ad_close_timeout' : 'ad_display_timeout',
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

  void _reportShowFailure(_AdShowRequest request, String reason) {
    ps_event_fire("nskdh_ad_impression_fail", {
      "ad_pos_id": request.placeId,
      "reason": reason,
      if (request.ad case final ad?) "ad_code_id": ad.ad_identifer,
    });
  }

  void _finishShow(_AdShowRequest request, {String? failure}) {
    if (!_releaseShow(request)) return;
    final ad = request.ad!;
    if (failure == null) {
      final closedAt = DateTime.now();
      _savedTime = closedAt;
      ps_event_fire("nskdh_ad_imp_close", {
        "ad_pos_id": request.placeId,
        "msg": "impsus",
        "ad_format": ad.getTypeToServer(),
        "ad_code_id": ad.ad_identifer,
      });
      if (ad.type == "reward") {
        unawaited(
          _recordRewardClose(closedAt.difference(request.displayedAt!)),
        );
      }
    } else {
      _reportShowFailure(request, failure);
    }
    _reloadAd(ad);
    if (request.context.mounted) request.onClosed(failure == null);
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

  _AdShowRequest? _matchingShow(String adId, String source, String type) {
    final request = _activeShow;
    final ad = request?.ad;
    if (ad == null ||
        ad.ad_identifer != adId ||
        ad.source != source ||
        ad.type != type) {
      return null;
    }
    return request;
  }

  _AdShowRequest? _acceptDisplay(String adId, String source, String type) {
    final request = _matchingShow(adId, source, type);
    if (request == null || request.displayedAt != null) return null;
    request.displayedAt = DateTime.now();
    _armShowWatchdog(request);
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

  void adImpressionClondx(CloudXAd cloudxAd) async {
    double ecpms = cloudxAd.revenue;
    String adunit_format = cloudxAd.adFormat.value;
    print('adunit_format=$adunit_format');
    ps_ad_fire({
      "strange": ecpms * 1000000,
      "shiv": cloudxAd.networkName.toLowerCase(),
      "pothole": 'cloudx_sdk',
      "pharmacy": cloudxAd.adUnitId,
      "lenin": quizAdPlaceID,
      "buckskin": adunit_format.contains('rewarded') ? 'rv' : 'int',
    });
    adRevenues(ecpms);
    // to sdk
    AdjustAdRevenue adjustAdRevenue = AdjustAdRevenue('publisher_sdk');
    adjustAdRevenue.adRevenueNetwork = cloudxAd.networkName;
    adjustAdRevenue.setRevenue(ecpms, "USD");
    adjustAdRevenue.adRevenuePlacement = quizAdPlaceID;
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
  void _requestAd({List<int>? defaultIndex}) async {
    for (int i = 0; i < _ads.length; i++) {
      if (defaultIndex != null && !defaultIndex.contains(i)) {
        continue;
      }
      PSPigAdModel ad = _ads[i];
      if (_matchingShow(ad.ad_identifer, ad.source, ad.type) != null) continue;
      int status = ad.status;
      String type = ad.type;
      String source = ad.source;
      String adID = ad.ad_identifer;

      if (status == 0) {
        if (type == "interstitial") {
          if (source == "cloudx") {
            CloudX.loadInterstitial(adUnitId: adID);
          } else {
            ATInterstitialManager.loadInterstitialAd(
              placementID: adID,
              extraMap: {},
            );
          }
        } else if (type == "reward") {
          if (source == "cloudx") {
            CloudX.loadRewarded(adUnitId: adID);
          } else {
            ATRewardedManager.loadRewardedVideo(
              placementID: adID,
              extraMap: {},
            );
          }
        }
        "$runtimeType ad requesting [start],status = $status, type is $type, source is $source, id is $adID"
            .log();
      } else if (status == 1) {
        "$runtimeType ad requesting [requesting] status = $status, type is $type, source is $source, id is $adID"
            .log();
      } else {
        "$runtimeType ad requesting [requested] status = $status, type is $type, source is $source, id is $adID"
            .log();
      }
      ps_event_fire("ad_request", {
        "ad_code_id": adID,
        "ad_format": type,
        "ad_source_client": source,
      });
    }
  }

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
    _toponIntListener();
    _toponRvListener();
    _cloudxIntListener();
    _cloudxRvListener();
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _inBackground =
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused;
    binding.addObserver(this);
    _pigAdDelegateCreated = true;
  }

  void _toponIntListener() {
    ATListenerManager.interstitialEventHandler.listen((value) {
      switch (value.interstatus) {
        case InterstitialStatus.interstitialAdFailToLoadAD:
          _adDidLoadFailed(value.placementID, value.requestMessage, 'topon');
          break;
      // interstitial load finish
        case InterstitialStatus.interstitialAdDidFinishLoading:
          _adDidFinishLoad(toponInt: value);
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
            value.requestMessage,
          );
          break;
      // interstitial show succeed
        case InterstitialStatus.interstitialDidShowSucceed:
          _toponDisplayed(value.placementID, 'interstitial', value.extraMap);
          break;
      // interstitial clicked
        case InterstitialStatus.interstitialAdDidClick:
          adClicked();
          break;
      // Deeplink
        case InterstitialStatus.interstitialAdDidDeepLink:
          break;
      // interstitial closed
        case InterstitialStatus.interstitialAdDidClose:
          _adDidHidden(value.placementID, 'topon', 'interstitial');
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

  void _toponRvListener() async {
    ATListenerManager.rewardedVideoEventHandler.listen((value) {
      switch (value.rewardStatus) {
      // ad load fail
        case RewardedStatus.rewardedVideoDidFailToLoad:
          _adDidLoadFailed(value.placementID, value.requestMessage, 'topon');
          break;
      // ad load finish
        case RewardedStatus.rewardedVideoDidFinishLoading:
          _adDidFinishLoad(toponReward: value);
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
            value.requestMessage,
          );
          break;
      // The rewarded is successful, it is recommended to issue the reward in this callback
        case RewardedStatus.rewardedVideoDidRewardSuccess:
          break;
      // ad video clicked
        case RewardedStatus.rewardedVideoDidClick:
          adClicked();
          break;
      //Deeplink
        case RewardedStatus.rewardedVideoDidDeepLink:
          break;
        case RewardedStatus.rewardedVideoDidClose:
          _adDidHidden(value.placementID, 'topon', 'reward');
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

  void _cloudxIntListener() {
    CloudX.setInterstitialListener(
      CloudXInterstitialListener(
        onAdLoaded: (ad) {
          _adDidFinishLoad(cloudxAd: ad);
        },
        onAdLoadFailed: (adUnitId, error) {
          _adDidLoadFailed(adUnitId, error.message, 'cloudx');
        },
        onAdDisplayed: (ad) {
          _cloudxDisplayed(ad, 'interstitial');
        },
        onAdDisplayFailed: (ad, error) {
          _adDidDisplayedError(
            ad.adUnitId,
            'cloudx',
            'interstitial',
            error.message,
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
          _adDidFinishLoad(cloudxAd: ad);
        },
        onAdLoadFailed: (adUnitId, error) {
          _adDidLoadFailed(adUnitId, error.message, 'cloudx');
        },
        onAdDisplayed: (ad) {
          _cloudxDisplayed(ad, 'reward');
        },
        onAdDisplayFailed: (ad, error) {
          _adDidDisplayedError(ad.adUnitId, 'cloudx', 'reward', error.message);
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

  void _adDidFinishLoad({
    ATInterstitialResponse? toponInt,
    ATRewardResponse? toponReward,
    CloudXAd? cloudxAd,
  }) async {
    String adID = "";
    double revenue = 0;
    String networkName = "";
    String sdk = "";
    if (cloudxAd != null) {
      adID = cloudxAd.adUnitId;
      revenue = cloudxAd.revenue;
      networkName = "cloudx";
      sdk = "cloudx_sdk";
    }
    if (toponInt != null) {
      sdk = "topon_sdk";
      adID = toponInt.placementID;
      revenue = toponInt.extraMap["publisher_revenue"] ?? 0;
      networkName = "topon";
      String intInfo = await ATInterstitialManager.getInterstitialValidAds(
        placementID: adID,
      );
      try {
        List<dynamic> infoMap = json.decode(intInfo);
        if (infoMap.isNotEmpty) {
          Map<String, dynamic> d = infoMap.first;
          revenue = d["publisher_revenue"] ?? 0;
        }
      } catch (error) {
        "$runtimeType decode topon int info error $error".log();
      }
    }
    if (toponReward != null) {
      sdk = "topon_sdk";
      adID = toponReward.placementID;
      networkName = "topon";
      String intInfo = await ATRewardedManager.getRewardedVideoValidAds(
        placementID: adID,
      );
      try {
        List<dynamic> infoMap = json.decode(intInfo);
        if (infoMap.isNotEmpty) {
          Map<String, dynamic> d = infoMap.first;
          revenue = d["publisher_revenue"] ?? 0;
        }
      } catch (error) {
        "$runtimeType decode topon int info error $error".log();
      }
    }

    if (adID.isEmpty) {
      "$runtimeType ad did loaded but id is empty id = $adID".log();
      return;
    }

    int index = _ads.indexWhere((test) => test.ad_identifer == adID);
    if (index == -1) {
      "$runtimeType ad did loaded but cant find in ads data from id = $adID"
          .log();
      return;
    }

    _ads[index].status = 1;
    _ads[index].ecpm = revenue;
    _ads[index].networkName = networkName;
    _ads[index].sdk = sdk;
    "$runtimeType ad did load success [${_ads[index].source}] type = ${_ads[index].type} id = ${_ads[index].ad_identifer} ecpm = ${_ads[index].ecpm} network = ${_ads[index].networkName}"
        .log();
    ps_event_fire("nskdh_ad_return", {
      "ad_code_id": _ads[index].ad_identifer,
      "ad_format": _ads[index].type == "reward" ? "rv" : "int",
      "ad_source_client": _ads[index].networkName,
      "nskdh_ad_request_time": Random().nextInt(4),
    });
  }

  void _adDidLoadFailed(String adID, String reason, String type) {
    int index = _ads.indexWhere((test) => test.ad_identifer == adID);
    if (index == -1) {
      "$runtimeType ad did load failed but cant find in ads data from id = $adID"
          .log();
      return;
    }
    ps_event_fire("nskdh_ad_return_fail", {
      "ad_code_id": quizAdPlaceID ?? "",
      "ad_format": _ads[index].getTypeToServer(),
      "ad_source_client": type,
      "reason": reason,
    });
    // 延迟1s请求下一条避免出现请求频繁报错
    Future.delayed(Duration(seconds: 2), () {
      _requestAd(defaultIndex: [index]);
    });
  }

  void _toponDisplayed(String adId, String type, Map extraMap) {
    final request = _acceptDisplay(adId, 'topon', type);
    if (request == null) return;
    adImpression(extraMap);
    _adDidDisplayed(request);
    if (type == 'reward') setTxProgress();
  }

  void _cloudxDisplayed(CloudXAd ad, String type) {
    final request = _acceptDisplay(ad.adUnitId, 'cloudx', type);
    if (request == null) return;
    adImpressionClondx(ad);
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

  void _adDidHidden(String adId, String source, String type) {
    final request = _matchingShow(adId, source, type);
    final hadTimeout = _timedOutUnits.remove((adId, source, type));
    if (request == null) return;
    // A late close can reach the same unit before a retried ad starts.
    if (hadTimeout && request.displayedAt == null) return;
    _finishShow(
      request,
      failure: request.displayedAt == null ? 'ad_closed_before_display' : null,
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
    String reason,
  ) {
    final request = _matchingShow(adId, source, type);
    if (request == null) return;
    _finishShow(
      request,
      failure: reason.isEmpty ? 'ad_display_failed' : reason,
    );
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
