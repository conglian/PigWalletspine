import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/fortune_ads.dart';
import 'package:piggywalletspinearn/PSTool/ps_LocalProvider.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new install keeps its first local day across app opens', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final provider = PSLocalProvider.instance;
    await provider.init();
    expect(provider.isFortuneFirstDay(), isTrue);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(provider.ps_install_statusName, true);
    await provider.init();
    expect(provider.isFortuneFirstDay(), isTrue);

    final today = DateTime.now();
    expect(
      provider.isFortuneFirstDay(
        DateTime(today.year, today.month, today.day + 1),
      ),
      isFalse,
    );
  });

  test('a legacy install is returning even when opened today', () async {
    SharedPreferences.setMockInitialValues({'ps_install_status': true});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final provider = PSLocalProvider.instance;
    await provider.init();
    expect(provider.isFortuneFirstDay(), isFalse);
  });

  test('bundled or invalid FA config sends no offer requests', () async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final directory = await Directory.systemTemp.createTemp('fortune-disabled');
    addTearDown(() => directory.delete(recursive: true));
    for (final value in [null, '[1]', '{', '{"cash_task":true,"task_num":0}']) {
      final config = await PSFortuneConfig.load(remoteValue: value);
      expect(config.placements, isEmpty);
      expect(config.taskNum, 1);
      final requests = <String>[];
      final adapter = _TargetingAdapter((request) {
        requests.add(request.uri.path);
        return ResponseBody.fromString('', 204);
      });
      final ads = PSFortuneAds(
        createApi: (_) => FortuneAds(headers: () => headers, adapter: adapter),
        cacheDirectory: () async => directory,
      );
      addTearDown(ads.dispose);
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        payoutTaskCount: config.taskNum,
        placements: config.placements,
      );
      expect(requests, isEmpty);
      expect(ads.payoutOffers.value, isEmpty);
    }
  });

  test('all six switches map to their respective FA placements', () async {
    final config = await PSFortuneConfig.load(
      remoteValue: '''
{
  "home_icon": 1,
  "quiz_icon": 1,
  "wheel_icon": 1,
  "cash_task": 1,
  "quizpop_banner": 1,
  "wheelpop_banner": 1
}
''',
    );
    expect(config.placements, [
      PSFortunePlacement.homeIcon,
      PSFortunePlacement.quizIcon,
      PSFortunePlacement.wheelIcon,
      PSFortunePlacement.tasks,
      PSFortunePlacement.quizRewardBanner,
      PSFortunePlacement.wheelRewardBanner,
    ]);
    expect(config.taskNum, 1);
  });

  test(
    'targeting is sent on startup and after a payout batch completes',
    () async {
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-targeting',
      );
      addTearDown(() => directory.delete(recursive: true));
      final requests = <String, Map<String, String>>{};
      final refillRequested = Completer<void>();
      final config = await PSFortuneConfig.load(
        remoteValue: '''
{
  "home_icon": 1,
  "quiz_icon": 0,
  "cash_task": 1,
  "quizpop_banner": 1,
  "wheelpop_banner": 1,
  "task_num": 2
}
''',
      );
      var targeting = (
        isOrganicUser: true,
        isNewUser: true,
        payoutTaskCount: config.taskNum,
      );
      final adapter = _TargetingAdapter((request) {
        expect(request.method, 'POST');
        if (request.uri.path == '/api/charge') {
          final ids = (request.data as Map)['leg'] as List;
          return _payload([
            for (final id in ids) {'music': id, 'type': 1},
          ]);
        }
        expect(request.uri.path, '/api/team');
        final query = request.uri.queryParameters;
        final tag = query['worth']!;
        final previous = requests[tag];
        requests[tag] = query;
        if (tag != PSFortunePlacement.tasks.tag) {
          return ResponseBody.fromString('', 204);
        }
        if (previous != null && !refillRequested.isCompleted) {
          refillRequested.complete();
        }
        final batch = previous == null ? 'initial' : 'next';
        return _payload([
          for (var index = 0; index <= int.parse(query['requirem']!); index++)
            {
              'stuff': {
                'music': '$batch-task-$index',
                'dirt': 'https://ads.example.test/$batch/$index',
              },
            },
        ]);
      });
      final ads = PSFortuneAds(
        createApi: (_) => FortuneAds(headers: () => headers, adapter: adapter),
        cacheDirectory: () async => directory,
      );
      addTearDown(ads.dispose);
      await ads.prefetch(
        headers: headers,
        isOrganicUser: false,
        isNewUser: false,
        currentTargeting: (_) => targeting,
        payoutTaskCount: config.taskNum,
        placements: config.placements,
      );

      expect(
        requests.keys,
        unorderedEquals([
          PSFortunePlacement.homeIcon.tag,
          PSFortunePlacement.tasks.tag,
          PSFortunePlacement.quizRewardBanner.tag,
          PSFortunePlacement.wheelRewardBanner.tag,
        ]),
      );
      final icon = requests[PSFortunePlacement.homeIcon.tag]!;
      final payout = requests[PSFortunePlacement.tasks.tag]!;
      expect(
        (payout['beautifu'], payout['kind'], payout['requirem']),
        ('1', '1', '2'),
      );
      expect(
        (icon['beautifu'], icon['kind'], icon['requirem']),
        ('1', '1', '1'),
      );
      for (final placement in [
        PSFortunePlacement.quizRewardBanner,
        PSFortunePlacement.wheelRewardBanner,
      ]) {
        final banner = requests[placement.tag]!;
        expect(
          (banner['beautifu'], banner['kind'], banner['requirem']),
          ('1', '1', '1'),
        );
      }
      expect(ads.payoutTaskCount, 2);
      expect(ads.payoutOffers.value, hasLength(2));

      final resized = Completer<void>();
      void onPayoutChanged() {
        if (ads.payoutOffers.value.length == 1 && !resized.isCompleted) {
          resized.complete();
        }
      }

      ads.payoutOffers.addListener(onPayoutChanged);
      addTearDown(() => ads.payoutOffers.removeListener(onPayoutChanged));
      targeting = (isOrganicUser: false, isNewUser: false, payoutTaskCount: 0);
      await ads.refreshPayoutTaskStatus((_) async => true);
      await refillRequested.future.timeout(const Duration(seconds: 5));
      final refill = requests[PSFortunePlacement.tasks.tag]!;
      expect(
        (refill['beautifu'], refill['kind'], refill['requirem']),
        ('0', '0', '1'),
      );
      expect(ads.payoutTaskCount, 1);
      expect(ads.payoutOffers.value, hasLength(1));
      await resized.future.timeout(const Duration(seconds: 5));
    },
  );
}

ResponseBody _payload(List<Map<String, Object?>> rows) =>
    ResponseBody.fromString(
      jsonEncode({'stay': 200, 'pizza': rows}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _TargetingAdapter implements HttpClientAdapter {
  _TargetingAdapter(this.respond);

  final ResponseBody Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}
