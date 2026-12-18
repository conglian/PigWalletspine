import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSModel/PSAdModel.dart';
import 'package:piggywalletspinearn/PSTool/PSTBAEventTool.dart';
import 'package:piggywalletspinearn/PSTool/ps_ad_manger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinkup_sdk/anythink_sdk.dart';

const interstitialId = 'test_interstitial';
const rewardedId = 'test_rewarded';

class AdCallbacks {
  final cacheResponses = <bool>[];
  final closeResults = <bool>[];
}

class NativeAdTestHarness {
  NativeAdTestHarness(this.tester) {
    final clock = tester.binding.clock;
    final start = clock.now();
    manager = PSPigAds.forTest(
      monotonicNow: () => clock.now().difference(start),
    );
  }

  static const _channel = MethodChannel('com.piggywallet.spinfun.pro/cloudx');
  static const _adjustChannel = MethodChannel('com.adjust.sdk/api');
  static const _facebookChannel = MethodChannel(
    'com.example.piggywalletspinearn/facebook',
  );
  static const _analyticsChannel = MethodChannel('flutter_tba_info');

  final WidgetTester tester;
  late final PSPigAds manager;
  final loads = <String>[];
  final adCommands = <MethodCall>[];
  final readinessChecks = <String>[];
  final readyByMethod = <String, bool>{};
  final shows = <String>[];
  final releases = <String>[];
  final _requestIds = <String, String>{};
  Future<bool>? readiness;
  late BuildContext context;

  String requestIdFor(String adUnitId) => _requestIds[adUnitId]!;

  static Future<NativeAdTestHarness> mount(
    WidgetTester tester, {
    bool topOnInterstitial = false,
    bool topOnRewarded = false,
    bool deliverInitialLoadCallbacks = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final originalAnalyticsUrl = PSRequestHelpers.tba_event_Url;
    PSRequestHelpers.tba_event_Url = ':';

    final ads = NativeAdTestHarness(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    await ads.moveTo(AppLifecycleState.resumed);
    messenger.setMockMethodCallHandler(_channel, ads.onMethodCall);
    messenger.setMockMethodCallHandler(AnythinkSdk.channel, ads.onMethodCall);
    messenger.setMockMethodCallHandler(_adjustChannel, (_) async => null);
    messenger.setMockMethodCallHandler(_facebookChannel, (_) async => null);
    messenger.setMockMethodCallHandler(_analyticsChannel, (_) async => '');
    addTearDown(() async {
      await ads.manager.disposeForTest();
      AnythinkSdk.channel.setMethodCallHandler(null);
      PSRequestHelpers.tba_event_Url = originalAnalyticsUrl;
      messenger.setMockMethodCallHandler(_channel, null);
      messenger.setMockMethodCallHandler(AnythinkSdk.channel, null);
      messenger.setMockMethodCallHandler(_adjustChannel, null);
      messenger.setMockMethodCallHandler(_facebookChannel, null);
      messenger.setMockMethodCallHandler(_analyticsChannel, null);
    });

    await tester.pumpWidget(
      Builder(
        builder: (context) {
          ads.context = context;
          return const SizedBox();
        },
      ),
    );
    await ads.configure(
      topOnInterstitial: topOnInterstitial,
      topOnRewarded: topOnRewarded,
    );
    if (deliverInitialLoadCallbacks) {
      if (!topOnInterstitial) {
        await ads.emit('loaded', interstitialId);
      }
      if (topOnRewarded) {
        await ads.emitTopOnRewarded('rewardedVideoDidFinishLoading');
      } else {
        await ads.emit('loaded', rewardedId);
      }
    }
    return ads;
  }

  Future<void> configure({
    bool topOnInterstitial = false,
    bool topOnRewarded = false,
    bool compare = false,
    List<String> groupIds = const [],
  }) {
    return manager.init(
      inputAd: PSAdModel.fromJson({
        'jcyduijc': 100,
        'ewmgvdvf': 100,
        'nskdh_switch': compare,
        'group_id': groupIds,
        'nskdh_int': [
          _unit(
            interstitialId,
            'interstitial',
            source: topOnInterstitial ? 'topon' : 'cloudx',
          ),
        ],
        'nskdh_rv': [
          _unit(
            rewardedId,
            'reward',
            source: topOnRewarded ? 'topon' : 'cloudx',
          ),
        ],
      }),
    );
  }

  static Map<String, Object> _unit(
    String id,
    String type, {
    String source = 'cloudx',
  }) => {
    'twbvgilf': id,
    'gjqlbdeg': source,
    'ntuoinuo': type,
    'mtnbnrsg': 3000,
  };

  Future<Object?> onMethodCall(MethodCall call) async {
    final args = call.arguments as Map?;
    final rewarded = args?['rewarded'] == true;
    switch (call.method) {
      case 'isReady':
        final method = rewarded ? 'isRewardedReady' : 'isInterstitialReady';
        readinessChecks.add(method);
        return readyByMethod[method] ?? readiness ?? true;
      case 'hasInterstitialAdReady':
      case 'rewardedVideoReady':
        readinessChecks.add(call.method);
        return readyByMethod[call.method] ?? readiness ?? true;
      case 'loadInterstitialAd':
      case 'loadRewardedVideo':
        loads.add(call.method);
        return '';
      case 'load':
        adCommands.add(call);
        loads.add(rewarded ? 'loadRewarded' : 'loadInterstitial');
        return null;
      case 'getInterstitialValidAds':
      case 'getRewardedVideoValidAds':
        return '[]';
      case 'showInterstitialAd':
      case 'showRewardedVideo':
        _requestIds[args!['placementID'] as String] =
            args['showRequestId'] as String;
        shows.add(call.method);
        return '';
      case 'show':
        _requestIds[args!['adUnitId'] as String] = args['requestId'] as String;
        shows.add(rewarded ? 'showRewarded' : 'showInterstitial');
        return null;
      case 'release':
        releases.add(args!['requestId'] as String);
        return null;
      default:
        return null;
    }
  }

  AdCallbacks show(String placement) {
    final callbacks = AdCallbacks();
    manager.ps_showAd(
      context,
      placement,
      showDialog: false,
      onCacheResponse: callbacks.cacheResponses.add,
      adDidClosed: callbacks.closeResults.add,
    );
    return callbacks;
  }

  Future<void> moveTo(AppLifecycleState state) async {
    final channel = SystemChannels.lifecycle;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMessage(state.toString()),
      (_) {},
    );
  }

  Future<void> emit(
    String event,
    String id, {
    String? requestId,
    bool includeRequestId = true,
    double revenue = 0,
    String? error,
    int? errorCode,
    Object? platformCode,
  }) async {
    await _emit(
      _channel,
      MethodCall(event, {
        'adUnitId': id,
        'rewarded': id == rewardedId,
        if (includeRequestId) 'requestId': requestId ?? _requestIds[id],
        'adFormat': id == rewardedId ? 'rewarded' : 'interstitial',
        'revenue': revenue,
        'networkName': 'test_network',
        'error': ?error,
        'errorCode': ?errorCode,
        'platformCode': ?platformCode,
      }),
    );
  }

  Future<void> emitTopOnInterstitial(
    String event, {
    String? requestId,
    bool includeRequestId = true,
    String message = 'Test TopOn interstitial callback',
    Map<String, Object> extras = const {},
  }) => _emitTopOn(
    'InterstitialCall',
    interstitialId,
    event,
    requestId: requestId,
    includeRequestId: includeRequestId,
    message: message,
    extras: extras,
  );

  Future<void> emitTopOnRewarded(
    String event, {
    String? requestId,
    Map<String, Object> extras = const {},
  }) => _emitTopOn(
    'RewardedVideoCall',
    rewardedId,
    event,
    requestId: requestId,
    message: 'Test TopOn rewarded callback',
    extras: extras,
  );

  Future<void> _emitTopOn(
    String method,
    String id,
    String event, {
    String? requestId,
    bool includeRequestId = true,
    required String message,
    Map<String, Object> extras = const {},
  }) {
    final nativeRequestId = requestId ?? _requestIds[id];
    return _emit(
      AnythinkSdk.channel,
      MethodCall(method, {
        'placementID': id,
        'callbackName': event,
        'requestMessage': message,
        'extraDic': {
          'publisher_revenue': 0.0,
          if (includeRequestId && nativeRequestId != null)
            'showRequestId': nativeRequestId,
          ...extras,
        },
      }),
    );
  }

  Future<void> _emit(MethodChannel channel, MethodCall call) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(call),
      (_) {},
    );
    await tester.pump();
  }
}
