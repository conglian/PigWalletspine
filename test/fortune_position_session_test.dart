import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_ads/fortune_ads.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';

import 'fixtures/fortune_ad_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bid tracking retries using the original train payload', (
    tester,
  ) async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final requests = <RequestOptions>[];
    final reports = <Map<String, Object?>>[];
    final api = FortuneAds(
      headers: () => headers,
      baseUrl: 'https://ads.example.test',
      requestLogger: reports.add,
      adapter: _FixtureAdapter((request) {
        requests.add(request);
        if (requests.length == 1) {
          return ResponseBody.fromString('temporary', 503);
        }
        return ResponseBody.fromString('ok', 200);
      }),
    );
    addTearDown(api.close);

    final sent = api.reportAdEvent(
      placementTag: 'bid-placement',
      event: FortuneAdEvent.bidWin,
      payload: 'original-payload',
      pageUrl: Uri.parse('https://ads.example.test/landing'),
    );
    await tester.pump(Duration.zero);
    expect(requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 4999));
    expect(requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(2));
    await sent;
    for (final request in requests) {
      expect(request.uri.path, '/api/train');
      expect(request.method, 'POST');
      expect(request.uri.queryParameters, {'worth': 'bid-placement'});
      expect(request.data, {
        'mud': 'BID_WIN',
        'teaching': 'original-payload',
        'dirt': 'https://ads.example.test/landing',
      });
    }
    final attempts = reports.where((entry) => entry['event'] == 'request');
    expect(attempts.map((entry) => entry['eventId']).toSet(), hasLength(1));
    expect(attempts.map((entry) => entry['attempt']), [1, 2]);
  });

  testWidgets('train impressions and clicks do not retry after failure', (
    tester,
  ) async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final requests = <RequestOptions>[];
    final api = FortuneAds(
      headers: () => headers,
      adapter: _FixtureAdapter((request) {
        requests.add(request);
        return ResponseBody.fromString('failed', 503);
      }),
    );
    addTearDown(api.close);

    final sending = Future.wait([
      for (final event in [FortuneAdEvent.impression, FortuneAdEvent.click])
        api.reportAdEvent(
          placementTag: 'bid-placement',
          event: event,
          payload: 'payload',
        ),
    ]);
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(seconds: 60));
    expect(requests, hasLength(2));
    await sending;
    expect(
      requests.map((request) => request.uri.path),
      everyElement('/api/train'),
    );
    expect(
      requests.map((request) => (request.data as Map)['mud']),
      unorderedEquals(['IMP', 'CLICK']),
    );
  });

  test(
    'landing return refreshes the banner without a new impression',
    () async {
      const placement = PSFortunePlacement.wheelBanner;
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-refill-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final charges = <Object?>[];
      final mediaPaths = <String>[];
      var offerRequests = 0;
      final api = FortuneAds(
        headers: () => headers,
        adapter: _FixtureAdapter((request) {
          if (request.uri.path == '/api/charge') {
            charges.add(request.data);
            final taskId = (request.data as Map)['leg'].single;
            return _json({
              'stay': 200,
              'pizza': [
                {'type': 0, 'music': taskId},
              ],
            });
          }
          expect(request.uri.path, '/api/team');
          expect(request.uri.queryParameters['worth'], placement.tag);
          return switch (++offerRequests) {
            1 => _banner('original', 'original-task'),
            2 => _banner('replacement', 'reissued-task'),
            _ => ResponseBody.fromString('', 200),
          };
        }),
      );
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: MockClient((request) async {
          mediaPaths.add(request.url.path);
          return http.Response.bytes(base64Decode(fortunePngBase64), 200);
        }),
        logger: _QuietLog(),
      );
      addTearDown(ads.dispose);

      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        placements: [placement],
      );
      expect(offerRequests, 1);
      expect(charges, isEmpty);
      final placementState = ads.creative(placement);
      final original = placementState.value!;

      final unopened = ads.beginCreativeClick(original)!;
      ads.cancelLanding(unopened);
      await Future<void>.delayed(Duration.zero);
      expect(offerRequests, 1);
      expect(charges, isEmpty);

      await Future.wait([
        ads.reportImpression(original),
        ads.verifyCreativeImpression(original),
      ]);
      expect(offerRequests, 1);
      expect(placementState.value, same(original));
      expect(charges, [
        {
          'leg': ['original-task'],
        },
      ]);

      final session = ads.beginCreativeClick(original)!;
      ads.markLandingOpened(session);
      expect(placementState.value, same(original));
      expect(session.landingPage.path, '/original-task/landing');
      await ads.finishLanding(session);
      expect(charges, [
        {
          'leg': ['original-task'],
        },
        {
          'leg': ['original-task'],
        },
      ]);
      final replacement = placementState.value!;
      expect(replacement.taskId, 'reissued-task');
      expect(replacement.landingPage.path, '/reissued-task/landing');
      expect(replacement.impressionUrl?.path, '/reissued-task/impression');
      expect(replacement.clickUrl?.path, '/reissued-task/click');
      expect(offerRequests, 2);

      expect(mediaPaths.where((path) => path.endsWith('/impression')), [
        '/original-task/impression',
      ]);

      final nextSession = ads.beginCreativeClick(replacement)!;
      ads.markLandingOpened(nextSession);
      await ads.finishLanding(nextSession);
      expect(offerRequests, 4);
      expect(placementState.value, isNull);
    },
  );

  test(
    'a payout landing completes one row and waits for the remaining task',
    () async {
      const placement = PSFortunePlacement.tasks;
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-payout-dup-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final replacementRequested = Completer<void>();
      final replacementResponse = Completer<ResponseBody>();
      final charges = <Object?>[];
      var requests = 0;

      ResponseBody payoutResponse(List<Map<String, Object?>> offers) =>
          _json({'stay': 200, 'pizza': offers});

      Map<String, Object?> offer(String taskId, String creativeId) => {
        'stuff': {
          'music': taskId,
          'transiti': creativeId,
          'animal': taskId,
          'dirt': 'https://ads.example.test/$taskId/landing',
        },
      };

      final api = FortuneAds(
        headers: () => headers,
        adapter: _FixtureAdapter((request) {
          if (request.uri.path == '/api/charge') {
            charges.add(request.data);
            final taskId = (request.data as Map)['leg'].single as String;
            return payoutResponse([
              {
                'type': 1,
                'music': taskId,
                'transiti': taskId == 'clicked-task'
                    ? 'clicked-creative'
                    : 'sibling-creative',
                'bread': 10,
                'rope': 10,
                'mobile': 0,
              },
            ]);
          }
          if (request.uri.queryParameters['worth'] != placement.tag) {
            return ResponseBody.fromString('', 204);
          }
          switch (++requests) {
            case 1:
              return payoutResponse([
                offer('clicked-task', 'clicked-creative'),
                offer('sibling-task', 'sibling-creative'),
              ]);
            case 2:
              replacementRequested.complete();
              return replacementResponse.future;
            default:
              return payoutResponse([offer('new-task', 'new-creative')]);
          }
        }),
      );
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: MockClient((_) async => http.Response('', 200)),
        logger: _QuietLog(),
      );
      addTearDown(ads.dispose);
      final revenueEvents = <num?>[];
      ads.setEventReporter((
        event,
        observed, {
        required bool popup,
        num? revenue,
      }) {
        if (observed == placement && event == PSFortunePlacementEvent.revenue) {
          revenueEvents.add(revenue);
        }
      });

      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        payoutTaskCount: 2,
      );
      final [clicked, sibling] = ads.payoutOffers.value;
      await ads.reportPayoutImpression(clicked);
      final session = ads.beginPayoutClick(clicked)!;
      ads.markLandingOpened(session);
      expect(ads.payoutOffers.value, [clicked, sibling]);
      expect(requests, 1);
      expect(charges, isEmpty);
      expect(session.landingPage.path, '/clicked-task/landing');

      final credited = <String>[];
      Future<bool> credit(PSFortuneRewardRequest reward) async {
        credited.add(reward.rewardId);
        return true;
      }

      await ads.finishLanding(session, onCompleted: credit);
      await ads.finishLanding(session, onCompleted: credit);
      expect(requests, 1);
      expect(charges, [
        {
          'leg': ['clicked-task'],
        },
      ]);
      expect(credited, ['clicked-task']);
      expect(revenueEvents, isEmpty);
      final [completed, waitingSibling] = ads.payoutOffers.value;
      expect(completed.taskId, 'clicked-task');
      expect(completed.completed, isTrue);
      expect((completed.progress, completed.target), (10, 10));
      expect(waitingSibling, same(sibling));

      final checkingSibling = ads.verifyPayoutImpression(sibling, (
        rewardId,
      ) async {
        credited.add(rewardId);
        return true;
      });
      await replacementRequested.future.timeout(const Duration(seconds: 5));
      expect(credited, ['clicked-task', 'sibling-task']);
      replacementResponse.complete(
        payoutResponse([offer('reissued-task', 'clicked-creative')]),
      );
      await checkingSibling;
      expect(requests, 2);
      final replacement = ads.payoutOffers.value.single;
      expect(replacement.taskId, 'reissued-task');
      expect(replacement.landingPage.path, '/reissued-task/landing');
      expect(replacement.completed, isFalse);
    },
  );

  test(
    'an incomplete payout return updates progress and the only task triggers refill when complete',
    () async {
      const placement = PSFortunePlacement.tasks;
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'payout-progress-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final charges = <Object?>[];
      var requests = 0;
      var completed = false;
      final api = FortuneAds(
        headers: () => headers,
        adapter: _FixtureAdapter((request) {
          if (request.uri.path == '/api/charge') {
            charges.add(request.data);
            return _json({
              'stay': 200,
              'pizza': [
                {
                  'type': completed ? 1 : 0,
                  'music': 'refreshed-task',
                  'transiti': 'payout-creative',
                  'bread': completed ? 10 : 1,
                  'rope': 10,
                  'dirt': 'https://ads.example.test/refreshed/landing',
                },
              ],
            });
          }
          expect(request.uri.queryParameters['requirem'], '3');
          final isInitial = ++requests == 1;
          return _json({
            'stay': 200,
            'pizza': [
              {
                'master': 8,
                'stuff': {
                  'music': isInitial ? 'payout-task' : 'next-task',
                  'transiti': isInitial ? 'payout-creative' : 'next-creative',
                  'animal': isInitial ? 'Initial offer' : 'New offer',
                  'dirt': 'https://ads.example.test/original/landing',
                },
              },
            ],
          });
        }),
      );
      final credited = <String>[];
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        logger: _QuietLog(),
        onRewardCompleted: (reward) async {
          credited.add(reward.rewardId);
          return true;
        },
      );
      addTearDown(ads.dispose);
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        payoutTaskCount: 3,
        placements: [placement],
      );
      final original = ads.payoutOffers.value.single;
      expect((original.progress, original.target), (0, 8));
      await ads.reportPayoutImpression(original);
      final session = ads.beginPayoutClick(original)!;
      ads.markLandingOpened(session);
      expect(ads.payoutOffers.value.single, same(original));
      expect(charges, isEmpty);
      expect(requests, 1);

      await ads.finishLanding(session);
      expect(requests, 1);

      expect(charges, [
        {
          'leg': ['payout-task'],
        },
      ]);
      expect(credited, isEmpty);
      final offer = ads.payoutOffers.value.single;
      expect(offer.rewardId, original.rewardId);
      expect(offer.taskId, 'refreshed-task');
      expect(offer.title, 'Initial offer');
      expect(offer.landingPage.path, '/refreshed/landing');
      expect((offer.progress, offer.target, offer.completed), (1, 10, false));

      completed = true;
      final nextLanding = ads.beginPayoutClick(offer)!;
      ads.markLandingOpened(nextLanding);
      await ads.finishLanding(nextLanding);
      await ads.finishLanding(nextLanding);
      expect(requests, 2);
      expect(charges.last, {
        'leg': ['refreshed-task'],
      });
      expect(credited, [original.rewardId]);
      expect(ads.payoutOffers.value.single.taskId, 'next-task');
    },
  );

  test(
    'position 2 checks only a returned landing and recovers its ID',
    () async {
      const placement = PSFortunePlacement.wheelBanner;
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-landing-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final statusIds = <String>[];
      var offerCount = 0;
      final api = FortuneAds(
        headers: () => headers,
        adapter: _FixtureAdapter((request) {
          if (request.uri.path == '/api/charge') {
            final ids = (request.data as Map)['leg'] as List;
            statusIds.addAll(ids.cast<String>());
            if (statusIds.length == 1) {
              return ResponseBody.fromString('', 503);
            }
            return _json({
              'stay': 200,
              'pizza': [
                {'type': 1, 'transiti': 'original', 'music': 'rotated-id'},
              ],
            });
          }
          if (request.uri.queryParameters['worth'] != placement.tag) {
            return ResponseBody.fromString('', 204);
          }
          final original = ++offerCount == 1;
          final id = original ? 'original' : 'replacement';
          return _json({
            'stay': 200,
            'pizza': [
              {
                'stuff': {
                  'transiti': id,
                  'music': '$id-id',
                  'dirt': 'https://ads.example.test/$id/landing',
                  'picture': {
                    'while': 'https://ads.example.test/$id/image.png',
                  },
                },
              },
            ],
          });
        }),
      );
      addTearDown(api.close);
      final media = MockClient(
        (_) async => http.Response.bytes(base64Decode(fortunePngBase64), 200),
      );
      addTearDown(media.close);

      PSFortuneAds service({
        Future<bool> Function(PSFortuneRewardRequest)? onCompleted,
      }) {
        final ads = PSFortuneAds(
          createApi: (_) => api,
          cacheDirectory: () async => directory,
          mediaClient: media,
          logger: _QuietLog(),
          onRewardCompleted: onCompleted,
        );
        addTearDown(() => ads.setAppForeground(false));
        return ads;
      }

      Future<void> load(PSFortuneAds ads) =>
          ads.prefetch(headers: headers, isOrganicUser: true, isNewUser: false);

      final ads = service();
      await load(ads);
      final original = ads.creative(placement).value!;
      await ads.reportImpression(original);
      final session = ads.beginCreativeClick(
        original,
        rewardStage: 0,
        rewardAmount: 2.5,
        rewardConfigKey: 'cash_fa_taskreward',
      )!;
      expect(ads.creative(placement).value, same(original));
      ads.setAppForeground(false);
      ads.setAppForeground(true);
      await ads.finishLanding(session);
      expect(statusIds, isEmpty);
      expect(offerCount, 1);

      ads.markLandingOpened(session);
      expect(statusIds, isEmpty);
      await ads.finishLanding(session);
      await ads.finishLanding(session);
      expect(statusIds, ['original-id']);
      expect(offerCount, 2);
      expect(ads.creative(placement).value?.taskId, 'replacement-id');
      ads.setAppForeground(false);
      ads.setAppForeground(true);
      await Future<void>.delayed(Duration.zero);
      expect(statusIds, ['original-id']);
      expect(offerCount, 2);
      ads.setAppForeground(false);

      final recovered = Completer<PSFortuneRewardRequest>();
      final relaunched = service(
        onCompleted: (request) async {
          recovered.complete(request);
          return true;
        },
      );
      await load(relaunched);
      final reward = await recovered.future;
      expect(statusIds, ['original-id', 'original-id']);
      expect(reward.rewardId, 'original-id');
      expect(reward.taskId, 'rotated-id');
      expect(reward.rewardStage, 0);
      expect(reward.rewardAmount, 2.5);
      expect(reward.rewardConfigKey, 'cash_fa_taskreward');
    },
  );

  test('reopening a verified task keeps its original unpaid reward', () async {
    const placement = PSFortunePlacement.wheelRewardBanner;
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final directory = await Directory.systemTemp.createTemp('fortune-pending-');
    addTearDown(() => directory.delete(recursive: true));
    final charges = <Object?>[];
    final api = FortuneAds(
      headers: () => headers,
      adapter: _FixtureAdapter((request) {
        if (request.uri.path == '/api/charge') {
          charges.add(request.data);
          return _json({
            'stay': 200,
            'pizza': [
              {
                'type': 1,
                'music': 'reward-task',
                'transiti': 'reward-creative',
                'mobile': 12.5,
              },
            ],
          });
        }
        if (request.uri.queryParameters['worth'] != placement.tag) {
          return ResponseBody.fromString('', 204);
        }
        return _banner('reward-creative', 'reward-task');
      }),
    );
    final ads = PSFortuneAds(
      createApi: (_) => api,
      cacheDirectory: () async => directory,
      mediaClient: MockClient(
        (_) async => http.Response.bytes(base64Decode(fortunePngBase64), 200),
      ),
      logger: _QuietLog(),
    );
    addTearDown(ads.dispose);
    final analytics = <(PSFortunePlacementEvent, num?)>[];
    ads.setEventReporter((
      event,
      observed, {
      required bool popup,
      num? revenue,
    }) {
      if (observed == placement) analytics.add((event, revenue));
    });
    int completionCount() => analytics
        .where((entry) => entry.$1 == PSFortunePlacementEvent.taskComplete)
        .length;
    Iterable<num?> revenues() => analytics
        .where((entry) => entry.$1 == PSFortunePlacementEvent.revenue)
        .map((entry) => entry.$2);

    await ads.prefetch(headers: headers, isOrganicUser: true, isNewUser: false);
    final offer = ads.creative(placement).value!;
    final original = ads.beginCreativeClick(
      offer,
      rewardStage: 0,
      rewardAmount: 2.5,
    )!;
    ads.markLandingOpened(original);

    final attempts = <(String, int?, double?)>[];
    var canCredit = false;
    var credits = 0;
    Future<bool> credit(PSFortuneRewardRequest reward) async {
      attempts.add((reward.rewardId, reward.rewardStage, reward.rewardAmount));
      if (!canCredit) return false;
      credits++;
      return true;
    }

    await ads.finishLanding(original, onCompleted: credit);
    expect(credits, 0);
    expect(completionCount(), 1);
    expect(revenues(), [12.5]);
    final currentOffer = ads.creative(placement).value!;
    expect(currentOffer.taskId, offer.taskId);

    final reopened = ads.beginCreativeClick(
      currentOffer,
      rewardStage: 2,
      rewardAmount: 9,
    )!;
    ads.markLandingOpened(reopened);
    canCredit = true;
    await ads.finishLanding(reopened, onCompleted: credit);
    await ads.finishLanding(reopened, onCompleted: credit);

    expect(charges, [
      {
        'leg': ['reward-task'],
      },
      {
        'leg': ['reward-task'],
      },
    ]);
    expect(attempts, [('reward-task', 0, 2.5), ('reward-task', 0, 2.5)]);
    expect(credits, 1);
    expect(completionCount(), 1);
    expect(revenues(), [12.5, 12.5]);
  });

  test('revenue requires an explicit positive confirmed amount', () {
    final ads = PSFortuneAds(logger: _QuietLog());
    addTearDown(ads.dispose);
    final events =
        <(PSFortunePlacementEvent, PSFortunePlacement, bool, num?)>[];
    ads.setEventReporter((
      event,
      placement, {
      required bool popup,
      num? revenue,
    }) {
      events.add((event, placement, popup, revenue));
    });

    const placement = PSFortunePlacement.wheelRewardBanner;
    for (final amount in [0.0, -1.0, double.nan, double.infinity]) {
      ads.reportConfirmedRevenue(placement, amount: amount, popup: true);
    }
    expect(events, isEmpty);

    ads.reportConfirmedRevenue(placement, amount: 12.5, popup: true);
    expect(events, [(PSFortunePlacementEvent.revenue, placement, true, 12.5)]);
  });

  test(
    'FA revenue analytics keeps positive amounts and tags the placement',
    () {
      final events = <Map<String, dynamic>>[];
      final previousSink = psFortuneAnalyticsSink;
      psFortuneAnalyticsSink = (name, fields) =>
          events.add({'name': name, ...fields});
      addTearDown(() => psFortuneAnalyticsSink = previousSink);

      for (final (placement, placementName, amount) in [
        (PSFortunePlacement.homeIcon, 'home_icon', 3),
        (PSFortunePlacement.quizIcon, 'quiz_icon', 1),
        (PSFortunePlacement.wheelIcon, 'wheel_icon', 2),
        (PSFortunePlacement.tasks, 'cash_task', 12.5),
        (PSFortunePlacement.wheelRewardBanner, 'wheelpop_banner', 2.25),
        (PSFortunePlacement.quizRewardBanner, 'quizpop_banner', 5),
      ]) {
        reportPSFortuneEvent('fa_revenue', placement, revenue: amount);
        expect(events.last, {
          'name': 'fa_revenue',
          'task_nun_string': placementName,
          'revenue': amount,
        });
      }
      for (final amount in [null, 0, -1, double.nan, double.infinity]) {
        reportPSFortuneEvent(
          'fa_revenue',
          PSFortunePlacement.tasks,
          revenue: amount,
        );
      }
      expect(events, hasLength(6));
    },
  );

  test('payout analytics reports its placement and page attribution', () {
    final events = <String, Map<String, dynamic>>{};
    final previousSink = psFortuneAnalyticsSink;
    psFortuneAnalyticsSink = (name, fields) => events[name] = fields;
    addTearDown(() => psFortuneAnalyticsSink = previousSink);

    for (final name in [
      'fa_request',
      'fa_return',
      'fa_return_fail',
      'fa_chance',
      'fa_impression',
      'fa_click',
      'fa_task_complete',
      'fa_revenue',
    ]) {
      reportPSFortuneEvent(
        name,
        PSFortunePlacement.tasks,
        revenue: name == 'fa_revenue' ? 0.45 : null,
      );
    }

    expect(events, {
      'fa_request': {'task_nun_string': 'cash_task'},
      'fa_return': {'task_nun_string': 'cash_task'},
      'fa_return_fail': <String, dynamic>{},
      'fa_chance': <String, dynamic>{},
      'fa_impression': {'task_nun_string': 'cash_task', 'page': 'cash'},
      'fa_click': {'task_nun_string': 'cash_task', 'page': 'cash'},
      'fa_task_complete': {'task_nun_string': 'cash_task', 'page': 'cash'},
      'fa_revenue': {'task_nun_string': 'cash_task', 'revenue': 0.45},
    });
  });
}

ResponseBody _banner(String creativeId, String taskId) => _json({
  'stay': 200,
  'pizza': [
    {
      'stuff': {
        'transiti': creativeId,
        'music': taskId,
        'dirt': 'https://ads.example.test/$taskId/landing',
        'picture': {'while': 'https://ads.example.test/$taskId/image.png'},
        'drive': {
          'anywhere': 'https://ads.example.test/$taskId/impression',
          'dirt': 'https://ads.example.test/$taskId/click',
        },
      },
    },
  ],
});

ResponseBody _json(Map<String, Object?> data) => ResponseBody.fromString(
  jsonEncode(data),
  200,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

class _QuietLog extends PSFortuneAdsLog {
  @override
  Future<void> write(Map<String, Object?> fields) async {}
}
