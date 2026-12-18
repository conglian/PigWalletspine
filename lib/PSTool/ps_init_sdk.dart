import 'dart:async';
import 'dart:convert';
import 'dart:io';

// import 'package:anythink_sdk/at_init.dart';
import 'package:adjust_sdk/adjust.dart';
import 'package:adjust_sdk/adjust_ad_revenue.dart';
import 'package:adjust_sdk/adjust_attribution.dart';
import 'package:adjust_sdk/adjust_config.dart';
import 'package:cloudx_flutter/cloudx.dart';
import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tba_info/flutter_tba_info.dart';
import 'package:piggywalletspinearn/PSTool/PSFKManger.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_ad_manger.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinkup_sdk/at_init.dart';

import '../PSModel/PSAdModel.dart';
import '../PSModel/PSFkModel.dart';
import '../PSModel/PSNumberModel.dart';
import 'PSFortuneAds.dart';
import 'ps_WebKitView.dart';
import 'ps_adjust_deep_link.dart';
import 'ps_ad_group_analytics.dart';
import 'ps_ad_remote_config.dart';
import 'ps_adjust_gameplay.dart';
import 'ps_fortune_analytics.dart';
import 'ps_fortune_config.dart';
import 'ps_fortune_landing.dart';
import 'ps_fortune_reward_config.dart';
import 'PSLocale.dart';
import 'PSTBAEventTool.dart';
import 'PSToponChannel.dart';
import 'fortune_ads.dart';
import 'ps_fortune_ads_log.dart';

String decsgerew(String st) => utf8.decode(base64Decode(st));

class PSSDKHelpers {
  static final PSSDKHelpers _instance = PSSDKHelpers._internal();

  factory PSSDKHelpers() {
    return _instance;
  }

  PSSDKHelpers._internal();

  DateTime sj_topon_start = DateTime.now();

  DateTime sj_cloudx_start = DateTime.now();

  int sj_remoteConfigTryCount = 0;

  bool is_ad_suc = false;

  static const _toponChannelKey = 'ps_topon_channel';
  static const _attributionTimeout = Duration(seconds: 2);
  static const _remoteConfigTimeout = Duration(seconds: 10);
  static const _adjustDeepLinkEvents = EventChannel(
    'com.piggywallet.spinfun.pro/adjust_deeplinks',
  );
  PSToponChannel? _toponChannel;
  bool _toponChannelUpdatesEnabled = false;
  Future<void> _toponChannelUpdate = Future<void>.value();
  PSToponChannel? _adConfigChannel;
  FirebaseRemoteConfig? _adRemoteConfig;
  PSAdRemoteConfig? _activeAdRemote;
  final _homeReached = Completer<void>();
  final _fortuneGroupReporter = PSFortuneGroupReporter();
  PSFortuneConfig? _fortuneAdsConfig;
  Future<({FortuneAdsHeaders headers, bool isOrganicUser})>? _fortuneAdsContext;
  StreamSubscription<dynamic>? _adjustDeepLinkSubscription;
  int _latestDirectAdjustLink = 0;

  Future<void> initSDK() async {
    PSRequestHelpers().startEventRetry();
    startPSFortuneAnalytics();
    unawaited(
      PSFortuneAds.instance.setRewardHandler(grantPSFortuneLandingReward),
    );
    final adjustReady = _initAdjustSDk().catchError((Object error) {
      'Adjust initialization or attribution lookup failed: $error'.log();
    });
    final firebaseReady = _psinitloadFireBase(adjustReady).catchError(
      (Object error) {
        debugPrint(
          'app firebase remoteconfig fetch fail stage=instance error=$error',
        );
      },
    );
    unawaited(
      _homeReached.future.then((_) => _prefetchFortuneAdsOnHome(adjustReady)),
    );
    if (Platform.isAndroid) {
      _adjustDeepLinkSubscription ??= _adjustDeepLinkEvents
          .receiveBroadcastStream()
          .listen(
            (link) => unawaited(_processDirectAdjustLink(link, adjustReady)),
            onError: (Object error) {
              'Adjust deep link stream error: ${error.runtimeType}'.log();
            },
          );
    }
    final adDependenciesReady = Future.wait<void>([
      firebaseReady,
      _initCloudx(),
    ]).then<void>((_) {}).timeout(_remoteConfigTimeout, onTimeout: () {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initTopon(adjustReady, adDependenciesReady));
    });
  }

  void onHomeReached() {
    if (!_homeReached.isCompleted) _homeReached.complete();
  }

  Future<void> _prefetchFortuneAdsOnHome(Future<void> adjustReady) async {
    if (_fortuneAdsConfig != null) return;
    PSFortuneConfig? bundled;
    try {
      bundled = await PSFortuneConfig.loadBundled();
    } catch (error) {
      debugPrint(
        '[FortuneAds] fa_config bundled load failed type=${error.runtimeType}',
      );
    }
    _maybePrefetchFortuneAds(adjustReady, bundled: bundled);
  }

  Future<({FortuneAdsHeaders headers, bool isOrganicUser})> _prepareFortuneAds(
    Future<void> adjustReady,
  ) async {
    final isOrganicUser = _fortuneAdsOrganicUser(adjustReady);
    var headers = await FortuneAdsHeaders.fromDevice(
      fallbackCountryCode: PSLocale.current.country,
    );
    while (headers.packageName.isEmpty || headers.userId.isEmpty) {
      final reason = headers.packageName.isEmpty
          ? 'missing_package_name'
          : 'missing_user_id';
      unawaited(
        PSFortuneAdsLog.instance.write({
          'event': 'failed',
          'source': 'prefetch',
          'reason': reason,
        }),
      );
      await Future<void>.delayed(const Duration(seconds: 1));
      headers = await FortuneAdsHeaders.fromDevice(
        fallbackCountryCode: PSLocale.current.country,
      );
    }

    return (headers: headers, isOrganicUser: await isOrganicUser);
  }

  Future<void> _prefetchFortuneAds(
    Future<void> adjustReady,
    PSFortuneConfig config,
  ) async {
    try {
      final context = await (_fortuneAdsContext ??= _prepareFortuneAds(
        adjustReady,
      ));
      // 设备信息未就绪期间可能收到新配置，只应用最新的一份。
      if (!identical(config, _fortuneAdsConfig)) return;
      final provider = PSLocalProvider.instance;
      await PSFortuneAds.instance.prefetch(
        headers: context.headers,
        isOrganicUser: context.isOrganicUser,
        isNewUser: provider.isFortuneFirstDay(),
        payoutTaskCount: config.taskNum,
        currentTargeting: (_) {
          final channel = _toponChannel;
          return (
            isOrganicUser: channel == null
                ? context.isOrganicUser
                : channel == PSToponChannel.organic,
            isNewUser: provider.isFortuneFirstDay(),
            payoutTaskCount: config.taskNum,
          );
        },
        placements: config.placements,
      );
    } catch (error) {
      if (identical(config, _fortuneAdsConfig)) {
        _fortuneAdsConfig = null;
        _fortuneAdsContext = null;
      }
      unawaited(
        PSFortuneAdsLog.instance.write({
          'event': 'failed',
          'source': 'prefetch',
          'type': error.runtimeType.toString(),
        }),
      );
    }
  }

  void _maybePrefetchFortuneAds(
    Future<void> adjustReady, {
    FirebaseRemoteConfig? remote,
    PSFortuneConfig? bundled,
  }) {
    const key = PSFortuneConfig.remoteKey;
    PSFortuneConfig? remoteConfig;
    String? remoteSource;
    String? fetchStatus;
    try {
      final firebase = remote ?? FirebaseRemoteConfig.instance;
      final value = firebase.getValue(key);
      remoteConfig = PSFortuneConfig.fromRemote(value);
      remoteSource = value.source.name;
      fetchStatus = firebase.lastFetchStatus.name;
    } catch (error) {
      'app firebase remoteconfig $key error ${error.runtimeType}'.log();
    }
    final config = remoteConfig ?? bundled;
    final source = remoteConfig == null && bundled != null
        ? 'bundled'
        : remoteSource ?? 'unavailable';
    final enabled = config?.placements.map((item) => item.name).join(',') ?? '';
    debugPrint(
      '[FortuneAds] $key enabled=$enabled source=$source '
      'fetch_status=$fetchStatus switches=${config?.switches} '
      'task_num=${config?.taskNum} fa_group=${config?.faGroup} '
      'h5_open=${config?.h5Open}',
    );
    final previous = _fortuneAdsConfig;
    // 本地兜底只能用于首次选择，不能覆盖已激活的远程配置。
    if (config == null || (remoteConfig == null && previous != null)) return;
    // 打开方式和分组独立于广告位开关，变更时无需重新请求广告。
    PSFortuneAds.instance.openLandingExternally = config.h5Open == 1;
    unawaited(_fortuneGroupReporter.report(config.faGroup));
    if (previous != null &&
        previous.taskNum == config.taskNum &&
        listEquals(previous.placements, config.placements)) {
      return;
    }
    _fortuneAdsConfig = config;
    if (config.placements.isEmpty && _fortuneAdsContext == null) return;
    unawaited(_prefetchFortuneAds(adjustReady, config));
  }

  Future<bool> _fortuneAdsOrganicUser(Future<void> adjustReady) async {
    PSToponChannel? cachedChannel;
    try {
      final prefs = await SharedPreferences.getInstance();
      cachedChannel = PSToponChannel.values
          .asNameMap()[prefs.getString(_toponChannelKey)];
    } catch (_) {
      // Attribution can still be supplied by Adjust if the cache is unavailable.
    }
    if (_toponChannel == null) {
      await adjustReady.timeout(_attributionTimeout, onTimeout: () {});
    }
    return (_toponChannel ?? cachedChannel) == PSToponChannel.organic;
  }

  Future<void> _initCloudx() async {
    try {
      CloudX.setMinLogLevel(CloudXLogLevel.verbose);
      sj_cloudx_start = DateTime.now();
      final result = await CloudX.initialize(appKey: 'INul2RROLF7VbCiviezz5');
      if (result.success) {
        ps_event_fire('nskdh_ad_initsuc', {
          'ad_source_client': 'cloudx',
          'ad_init_time': DateTime.now()
              .difference(sj_cloudx_start)
              .inMilliseconds,
        });
        'CloudX initialized'.log();
      } else {
        'CloudX init failed: ${result.errorCodeName} ${result.message}'.log();
      }
    } catch (error) {
      'CloudX init error: $error'.log();
    }
  }

  Future<void> _initTopon(
    Future<void> adjustReady,
    Future<void> adDependenciesReady,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedChannel = PSToponChannel.values
          .asNameMap()[prefs.getString(_toponChannelKey)];
      if (_toponChannel == null && cachedChannel == null) {
        await adjustReady.timeout(_attributionTimeout, onTimeout: () {});
      }
      await adDependenciesReady;

      // 先设置全局流量分组，再初始化并加载广告。
      _toponChannelUpdatesEnabled = true;
      await _setToponChannel(
        _toponChannel ?? cachedChannel ?? PSToponChannel.other,
      );
      sj_topon_start = DateTime.now();
      await ATInitManger.initThinkUpSDK(
        appidStr: 'h69fbf5b324d2e',
        appidkeyStr: 'a6a5fd430dcfc69adb4220359cd1ad784',
      );
      ps_event_fire('nskdh_ad_initsuc', {
        'ad_source_client': 'topon',
        'ad_init_time': DateTime.now()
            .difference(sj_topon_start)
            .inMilliseconds,
      });
      'topon init Success'.log();
      await _toponChannelUpdate;
      PSPigAds().init_suc = true;
      _activateAdConfig(start: true);
      ps_session_fire();
      if (PSLocalProvider.instance.ps_install_status == false) {
        ps_install_fire();
        PSLocalProvider.instance.updateBool(
          PSLocalProvider.instance.ps_install_statusName,
          true,
        );
      }
      ATInitManger.setLogEnabled(logEnabled: kDebugMode);
    } catch (error) {
      'topon init error=$error'.log();
      Timer(const Duration(seconds: 1), () {
        unawaited(_initTopon(adjustReady, adDependenciesReady));
      });
    }
  }

  Future<void> _setToponChannel(PSToponChannel channel) {
    final update = _toponChannelUpdate.then((_) async {
      if (channel == _adConfigChannel) return;
      await ATInitManger.setCustomDataMap(
        customDataMap: {'channel': channel.name},
      );
      _adConfigChannel = channel;
      _activateAdConfig();
    });
    _toponChannelUpdate = update.catchError((Object error) {
      'TopOn channel update failed: $error'.log();
    });
    return update;
  }

  void _recordToponChannel(AdjustAttribution attribution) {
    final channel = PSToponChannel.fromAdjust(
      network: attribution.network,
      trackerName: attribution.trackerName,
    );
    if (channel == null || channel == _toponChannel) return;

    _toponChannel = channel;
    unawaited(_saveToponChannel(channel));
    if (_toponChannelUpdatesEnabled) {
      unawaited(_setToponChannel(channel));
    }
  }

  void _activateAdConfig({bool start = false}) {
    final ads = PSPigAds();
    final channel = _adConfigChannel;
    if (!ads.init_suc || channel == null) return;

    final remote = _adRemoteConfig;
    final selected = remote == null
        ? null
        : PSAdRemoteConfig.select(
            channel: channel,
            read: (key) => remote.getValue(key).asString(),
          );
    final sameRemote =
        selected?.key == _activeAdRemote?.key &&
        selected?.json == _activeAdRemote?.json;
    if (!start && sameRemote) return;
    _activeAdRemote = selected;
    final model = selected?.model ?? PSAdModel.fromJson(ps_defaultAdConfig);
    ads.psPigAdModel = model;
    if (selected != null && !sameRemote) {
      'app firebase remoteconfig selected ${selected.key}'.log();
      unawaited(reportPSAdGroup(model));
    } else if (selected == null) {
      setPSAdGroupProperties(model);
    }
    unawaited(ads.init(inputAd: model));
  }

  Future<void> _saveToponChannel(PSToponChannel channel) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (channel == _toponChannel) {
        await prefs.setString(_toponChannelKey, channel.name);
      }
    } catch (error) {
      'TopOn channel cache failed: $error'.log();
    }
  }

  Future<void> _initAdjustSDk() async {
    const String appToken1 = 't84ar6u7tse8'; // relsease
    var disId = await FlutterTbaInfo.instance.getDistinctId();
    'disId=$disId'.log();
    Adjust.addGlobalCallbackParameter('customer_user_id', disId);
    final config = AdjustConfig(appToken1, AdjustEnvironment.production);
    config.logLevel = AdjustLogLevel.verbose;
    if (Platform.isAndroid) {
      // The first app open already follows the normal onboarding/home flow.
      config.isDeferredDeeplinkOpeningEnabled = false;
      config.deferredDeeplinkCallback = (link) {
        if (parsePSAdjustDeepLink(link) != null) {
          'Adjust deferred deep link received'.log();
        }
      };
    }
    // 归因信息
    config.attributionCallback = (AdjustAttribution attributionChangedData) {
      _recordToponChannel(attributionChangedData);
      print('[Adjust]: Attribution changed!');
      if (attributionChangedData.trackerToken != null) {
        print(
          '[Adjust]: Tracker token: ${attributionChangedData.trackerToken}',
        );
      }
      if (attributionChangedData.trackerName != null) {
        ps_event_fire('adjust_suc', {
          'adjust_user': attributionChangedData.trackerName == 'Organic'
              ? 0
              : 1,
        });
        print('[Adjust]: Tracker name: ${attributionChangedData.trackerName}');
        if (attributionChangedData.trackerName != 'Organic') {
          ps_event_fire('organic_to_buy', {});
          // _toHome();
        }
      }
      if (attributionChangedData.campaign != null) {
        print('[Adjust]: Campaign: ${attributionChangedData.campaign}');
      }
      if (attributionChangedData.network != null) {
        print('[Adjust]: Network: ${attributionChangedData.network}');
      }
      if (attributionChangedData.creative != null) {
        print('[Adjust]: Creative: ${attributionChangedData.creative}');
      }
      if (attributionChangedData.adgroup != null) {
        print('[Adjust]: Adgroup: ${attributionChangedData.adgroup}');
      }
      if (attributionChangedData.clickLabel != null) {
        print('[Adjust]: Click label: ${attributionChangedData.clickLabel}');
      }
      if (attributionChangedData.fbInstallReferrer != null) {
        print(
          '[Adjust]: facebook install referrer: ${attributionChangedData.fbInstallReferrer}',
        );
      }
      if (attributionChangedData.jsonResponse != null) {
        print(
          '[Adjust]: JSON Response: ${attributionChangedData.jsonResponse}',
        );
      }
    };
    Adjust.initSdk(config);
    PSAdjustGameplay.instance.sdkReady();
    ps_event_fire('adjust_req', {});
    final attribution = await Adjust.getAttributionWithTimeout(
      _attributionTimeout.inMilliseconds,
    );
    if (attribution != null && _toponChannel == null) {
      _recordToponChannel(attribution);
    }
  }

  Future<void> _processDirectAdjustLink(
    Object? value,
    Future<void> adjustReady,
  ) async {
    final link = parsePSAdjustDeepLink(value);
    if (link == null) return;

    final request = ++_latestDirectAdjustLink;
    final destination = psAppDeepLinkDestination(link);
    if (destination != null) routePSExternalDeepLink(destination);

    await adjustReady;
    final resolved = await processPSAdjustDeepLink(link);
    if (destination != null ||
        link.scheme != 'https' ||
        request != _latestDirectAdjustLink ||
        resolved == null) {
      return;
    }
    final resolvedDestination = psAppDeepLinkDestination(resolved);
    if (resolvedDestination != null) routePSExternalDeepLink(resolvedDestination);
  }

  Future<void> _psinitloadFireBase(Future<void> adjustReady) async {
    final remoteConfig = FirebaseRemoteConfig.instance;
    "app firebase init".log();
    "app firebase loading".log();
    const fetchLog = 'app firebase remoteconfig fetch';
    final attempt = sj_remoteConfigTryCount + 1;
    final elapsed = Stopwatch()..start();
    var stage = 'ensureInitialized';
    debugPrint('$fetchLog start attempt=$attempt stage=$stage');
    final pendingLog = Timer(_remoteConfigTimeout, () {
      debugPrint(
        '$fetchLog pending attempt=$attempt stage=$stage '
        'elapsed_ms=${elapsed.elapsedMilliseconds}',
      );
    });
    try {
      try {
        await remoteConfig.ensureInitialized();
        _adRemoteConfig = remoteConfig;
        stage = 'applyCachedRewardConfig';
        await _applyFortuneRewardConfig(remoteConfig);
        if (_homeReached.isCompleted) {
          _maybePrefetchFortuneAds(adjustReady, remote: remoteConfig);
        }
        stage = 'setConfigSettings';
        await remoteConfig.setConfigSettings(
          RemoteConfigSettings(
            fetchTimeout: _remoteConfigTimeout,
            minimumFetchInterval: const Duration(hours: 1),
          ),
        );
        stage = 'fetchAndActivate';
        debugPrint(
          '$fetchLog request attempt=$attempt elapsed_ms=${elapsed.elapsedMilliseconds}',
        );
        final activated = await remoteConfig.fetchAndActivate();
        debugPrint(
          '$fetchLog success attempt=$attempt activated=$activated '
          'fetch_status=${remoteConfig.lastFetchStatus.name} '
          'last_fetch_at=${remoteConfig.lastFetchTime.toUtc().toIso8601String()} '
          'elapsed_ms=${elapsed.elapsedMilliseconds}',
        );
      } catch (error) {
        debugPrint(
          '$fetchLog fail attempt=$attempt stage=$stage '
          'elapsed_ms=${elapsed.elapsedMilliseconds} error=$error',
        );
        rethrow;
      } finally {
        pendingLog.cancel();
        elapsed.stop();
        // Offline requests can use the last activated copy.
        _activateAdConfig();
        await _applyFortuneRewardConfig(remoteConfig);
        _maybePrefetchFortuneAds(adjustReady, remote: remoteConfig);
      }

      final gp152_pig_number = remoteConfig
          .getValue('gp152_pig_number')
          .asString();
      if (gp152_pig_number != '') {
        try {
          Map<String, dynamic> jsonMap = json.decode(gp152_pig_number);
          var intModel = AppConfig.fromJson(jsonMap);
          PSNumberHelpers().intModel = intModel;
          "app firebase remoteconfig gp152_pig_number data $jsonMap".log();
        } catch (error) {
          print("app firebase remoteconfig gp152_pig_number error ${error}");
        }
      }

      final c152pig_android_fb = remoteConfig
          .getValue("c152pig_android_fb")
          .asString();
      // facebook_init
      if (c152pig_android_fb != '') {
        "app firebase remoteconfig c152pig_android_fb data $c152pig_android_fb"
            .log();
        Map<String, dynamic> jsonMap = json.decode(c152pig_android_fb);
        PSFacebookAnalytics.init(
          appId: jsonMap['app_id'],
          clientToken: jsonMap['client_token'],
          appName: jsonMap['app_name'],
        );
      } else {
        'c152pig_android_fb=默认'.log();
        PSFacebookAnalytics.init(
          appId: '3083467831849635',
          clientToken: '7d8a9303f209a20ddf9213b726a897af',
          appName: 'C152GP',
        );
      }

      // 新用户流程中的ad开关
      // 给默认值，确保不存在 Key 时不会报错
      await remoteConfig.setDefaults(<String, dynamic>{
        'new_ad_console': 0, // 默认值
      });
      int new_ad_console = remoteConfig.getValue('new_ad_console').asInt();
      if (new_ad_console != null) {
        "app firebase remoteconfig new_ad_console data $new_ad_console".log();
        PSLocalProvider.instance.updateint(
          PSLocalProvider.instance.new_ad_consoleName,
          new_ad_console,
        );
      }

      final gp152_control = remoteConfig.getValue('gp152_control').asString();
      if (gp152_control != '') {
        try {
          Map<String, dynamic> jsonMap = json.decode(gp152_control);
          var fkModel = PSFkModel.fromJson(jsonMap);
          PSFKManger().fkModel = fkModel;
          "app firebase remoteconfig gp152_control data $jsonMap".log();
        } catch (error) {
          print("app firebase remoteconfig gp152_control error ${error}");
        }
      }

      // 新用户流程中的ad开关
      // 给默认值，确保不存在 Key 时不会报错
      await remoteConfig.setDefaults(<String, dynamic>{
        'quiz_console': 5, // 默认值
      });
      int quiz_console = remoteConfig.getValue('quiz_console').asInt();
      if (quiz_console != null) {
        PSLocalProvider.instance.updateint(
          PSLocalProvider.instance.quiz_consoleName,
          quiz_console,
        );
        "app firebase remoteconfig new_ad_console data $quiz_console".log();
      }
    } catch (e, s) {
      print("RemoteConfig fetch error: $e");
      sj_remoteConfigTryCount += 1;
      if (sj_remoteConfigTryCount <= 60) {
        Future.delayed(Duration(seconds: 1), () {
          _psinitloadFireBase(adjustReady);
        });
      } else {
        // PSPigAds().init();
      }
    }
  }

  Future<void> _applyFortuneRewardConfig(FirebaseRemoteConfig remote) async {
    const key = PSFortuneRewardConfig.remoteKey;
    try {
      await PSFortuneRewardConfig.instance.applyRemote(
        remote.getValue(key).asString(),
      );
    } catch (error) {
      'app firebase remoteconfig $key error ${error.runtimeType}'.log();
    }
  }

  // 上报收入
  sj_sendintTopOnAdToSdk(Map extraMap) async {
    final revenue = extraMap["publisher_revenue"] ?? 0;
    final network = extraMap["network_name"];
    final currency = extraMap["currency"] ?? "";
    try {
      AdjustAdRevenue adjustAdRevenue = AdjustAdRevenue('topon_sdk');
      adjustAdRevenue.setRevenue(revenue, 'USD');
      adjustAdRevenue.adRevenueNetwork = network;
      Adjust.trackAdRevenue(adjustAdRevenue);
      // await PSFacebookAnalytics.logPurchase(revenue, 'USD');
      "af logs:: af revenue success ${revenue}".log();
    } catch (e) {
      "af logs:: af revenue error $e".log();
    }
  }
}

class PSFacebookAnalytics {
  static final _channel = MethodChannel(
    "com.example.piggywalletspinearn/facebook",
  );

  /// 初始化 Facebook SDK（动态传入 appId、clientToken、appName）
  static Future<void> init({
    required String appId,
    required String clientToken,
    required String appName,
  }) async {
    await _channel.invokeMethod("initFacebook", {
      "app_id": appId,
      "client_token": clientToken,
      "app_name": appName,
    });
  }

  /// 购买打点（无参数）
  static Future<void> logPurchase(double amount, String currency) async {
    'logPurchase'.log();
    await _channel.invokeMethod("logPurchase", {
      "amount": amount,
      "currency": currency,
    });
  }
}
