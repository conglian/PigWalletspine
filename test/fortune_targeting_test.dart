import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/services.dart';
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

  test('invalid or disabled remote values do not enable FA offers', () async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final directory = await Directory.systemTemp.createTemp('fortune-disabled');
    addTearDown(() => directory.delete(recursive: true));
    for (final (value, source) in [
      (null, ValueSource.valueStatic),
      ('{"cash_task":1}', ValueSource.valueDefault),
      ('', ValueSource.valueRemote),
      ('[1]', ValueSource.valueRemote),
      ('{', ValueSource.valueRemote),
      ('{}', ValueSource.valueRemote),
      ('{"cash_task":0,"home_icon":0}', ValueSource.valueRemote),
      (
        '{"cash_task":true,"home_icon":"1","task_num":0}',
        ValueSource.valueRemote,
      ),
    ]) {
      final config = PSFortuneConfig.fromRemote(
        RemoteConfigValue(value == null ? null : utf8.encode(value), source),
      );
      final placements = config?.placements ?? const <PSFortunePlacement>[];
      expect(placements, isEmpty);
      expect(config?.taskNum ?? 1, 1);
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
        payoutTaskCount: config?.taskNum ?? 1,
        placements: placements,
      );
      expect(requests, isEmpty);
      expect(ads.payoutOffers.value, isEmpty);
    }
  });

  test('bundled FA config enables its integer switches', () async {
    const asset = 'assets/File/fa_config.json';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    rootBundle.evict(asset);
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      if (const StringCodec().decodeMessage(message) != asset) return null;
      return ByteData.sublistView(
        utf8.encode(
          '{"fa_group":"A","h5_open":1,"home_icon":0,"quiz_icon":"1",'
          '"cash_task":1,"task_num":2}',
        ),
      );
    });
    addTearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.evict(asset);
    });

    final config = await PSFortuneConfig.loadBundled();
    expect(config?.faGroup, 'A');
    expect(config?.h5Open, 1);
    expect(config?.placements, [PSFortunePlacement.tasks]);
    expect(config?.switches, {'home_icon': 0, 'cash_task': 1});
    expect(config?.taskNum, 2);
  });

  test('only integer h5_open 1 selects the external browser', () {
    for (final (value, expected) in [
      (0, 0),
      (1, 1),
      (null, 0),
      (-1, 0),
      (2, 0),
      ('1', 0),
      (true, 0),
      (1.0, 0),
    ]) {
      final config = PSFortuneConfig.fromRemote(
        RemoteConfigValue(
          utf8.encode(jsonEncode({'h5_open': value})),
          ValueSource.valueRemote,
        ),
      )!;
      expect(config.h5Open, expected, reason: 'h5_open=${jsonEncode(value)}');
      expect(config.switches, isEmpty);
      expect(config.placements, isEmpty);
    }
  });

  test('all six remote switches map to their respective FA placements', () {
    final config = PSFortuneConfig.fromRemote(
      RemoteConfigValue(
        utf8.encode('''
{
  "home_icon": 1,
  "quiz_icon": 1,
  "wheel_icon": 1,
  "cash_task": 1,
  "quizpop_banner": 1,
  "wheelpop_banner": 1
}
'''),
        ValueSource.valueRemote,
      ),
    )!;
    expect(config.placements, [
      PSFortunePlacement.homeIcon,
      PSFortunePlacement.quizIcon,
      PSFortunePlacement.wheelIcon,
      PSFortunePlacement.tasks,
      PSFortunePlacement.quizRewardBanner,
      PSFortunePlacement.wheelRewardBanner,
    ]);
    expect(config.taskNum, 1);
    expect(config.h5Open, 0);
  });

  test(
    'late FA config adds only new slots and resizes the next payout batch',
    () async {
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp('fortune-late');
      addTearDown(() => directory.delete(recursive: true));
      final events = <String>[];
      final counts = <int>[];
      final adapter = _TargetingAdapter((request) {
        if (request.uri.path == '/api/charge') {
          final id = (request.data as Map)['leg'].single as String;
          events.add('check $id');
          return _payload([
            {'music': id, 'type': 1},
          ]);
        }
        final query = request.uri.queryParameters;
        final slot = query['worth'];
        events.add('load $slot');
        if (slot != PSFortunePlacement.tasks.tag) {
          return ResponseBody.fromString('', 204);
        }
        final count = int.parse(query['requirem']!);
        counts.add(count);
        return _payload([
          for (var i = 0; i < count; i++)
            {
              'stuff': {
                'music': 'batch${counts.length}-$i',
                'dirt': 'https://ads.example.test/task/$i',
              },
            },
        ]);
      });
      final ads = PSFortuneAds(
        createApi: (_) => FortuneAds(headers: () => headers, adapter: adapter),
        cacheDirectory: () async => directory,
      );
      addTearDown(ads.dispose);
      Future<void> apply(String raw) {
        final config = PSFortuneConfig.fromRemote(
          RemoteConfigValue(utf8.encode(raw), ValueSource.valueRemote),
        )!;
        return ads.prefetch(
          headers: headers,
          isOrganicUser: true,
          isNewUser: false,
          payoutTaskCount: config.taskNum,
          placements: config.placements,
        );
      }

      await apply('{"cash_task":0,"home_icon":0}');
      expect(events, isEmpty);
      await apply('{"cash_task":1,"task_num":2}');
      final original = ads.payoutOffers.value;
      expect(original, hasLength(2));
      const updated = '{"cash_task":1,"task_num":3,"home_icon":1}';
      await apply(updated);
      await apply(updated);
      expect(ads.payoutOffers.value, same(original));
      final payoutLoad = 'load ${PSFortunePlacement.tasks.tag}';
      expect(events, [payoutLoad, 'load ${PSFortunePlacement.homeIcon.tag}']);
      events.clear();

      Future<void> returnFromTask(PSFortunePayoutOffer task) async {
        final session = ads.beginPayoutClick(task)!;
        ads.markLandingOpened(session, onCompleted: (_) async => true);
        ads.setAppForeground(false);
        ads.setAppForeground(true);
        await ads.finishLanding(session, fromExternalReturn: true);
      }

      await returnFromTask(original.first);
      expect(events, ['check batch1-0']);
      expect(ads.payoutOffers.value.first.completed, isTrue);
      expect(ads.payoutOffers.value.last, same(original.last));
      await returnFromTask(original.last);
      expect(events, ['check batch1-0', 'check batch1-1', payoutLoad]);
      expect(counts, [2, 3]);
      expect(ads.payoutOffers.value, hasLength(3));
      await apply('{"cash_task":0,"home_icon":0}');
      expect(ads.payoutOffers.value, isEmpty);
      expect(counts, [2, 3]);
    },
  );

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
      final config = PSFortuneConfig.fromRemote(
        RemoteConfigValue(
          utf8.encode('''
{
  "home_icon": 1,
  "quiz_icon": 0,
  "cash_task": 1,
  "quizpop_banner": 1,
  "wheelpop_banner": 1,
  "task_num": 2
}
'''),
          ValueSource.valueRemote,
        ),
      )!;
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
