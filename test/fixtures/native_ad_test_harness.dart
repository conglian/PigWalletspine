import 'package:cloudx_flutter/cloudx.dart';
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
  NativeAdTestHarness(this.tester);

  static const _channel = MethodChannel('cloudx_flutter_sdk');
  static const _adjustChannel = MethodChannel('com.adjust.sdk/api');
  static const _facebookChannel = MethodChannel(
    'com.example.piggywalletspinearn/facebook',
  );
  static const _analyticsChannel = MethodChannel('flutter_tba_info');

  final WidgetTester tester;
  final manager = PSPigAds();
  final readinessChecks = <String>[];
  final shows = <String>[];
  Future<bool>? readiness;
  late BuildContext context;

  static Future<NativeAdTestHarness> mount(
    WidgetTester tester, {
    bool topOnInterstitial = false,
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
    addTearDown(() {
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
    await CloudX.initialize(appKey: 'test');

    await ads.manager.init(
      inputAd: PSAdModel.fromJson({
        'jcyduijc': 100,
        'ewmgvdvf': 100,
        'nskdh_switch': false,
        'nskdh_int': [
          _unit(
            interstitialId,
            'interstitial',
            source: topOnInterstitial ? 'topon' : 'cloudx',
          ),
        ],
        'nskdh_rv': [_unit(rewardedId, 'reward')],
      }),
    );
    if (!topOnInterstitial) {
      await ads.emit('OnInterstitialLoadedEvent', interstitialId);
    }
    await ads.emit('OnRewardedLoadedEvent', rewardedId);
    return ads;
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
    switch (call.method) {
      case 'isInitialized':
        return true;
      case 'isInterstitialReady':
      case 'isRewardedReady':
      case 'hasInterstitialAdReady':
        readinessChecks.add(call.method);
        return readiness ?? true;
      case 'loadInterstitialAd':
        return '';
      case 'getInterstitialValidAds':
        return '[]';
      case 'showInterstitialAd':
        shows.add(call.method);
        return '';
      case 'showInterstitial':
      case 'showRewarded':
        shows.add(call.method);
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

  Future<void> emit(String event, String id) async {
    await _emit(
      _channel,
      MethodCall(event, {
        'adUnitId': id,
        'ad': {
          'adUnitId': id,
          'adFormat': id == interstitialId ? 'interstitial' : 'rewarded',
        },
        'error': {'code': 4006, 'message': 'Test display failure'},
      }),
    );
  }

  Future<void> emitTopOnInterstitial(String event) async {
    await _emit(
      AnythinkSdk.channel,
      MethodCall('InterstitialCall', {
        'placementID': interstitialId,
        'callbackName': event,
        'requestMessage': 'Test TopOn interstitial callback',
        'extraDic': {'publisher_revenue': 0.0},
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
