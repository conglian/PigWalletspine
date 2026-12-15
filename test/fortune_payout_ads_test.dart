import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/fortune_ads.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_ads_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'keeps the payout batch until all three tasks complete and refreshes once',
    () async {
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
        appVersion: '2.3.1',
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-payout-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final initialOffer = Completer<ResponseBody>();
      final firstStatus = Completer<ResponseBody>();
      final firstStatusRequested = Completer<void>();
      final replacementRequested = Completer<void>();
      final replacementResponse = Completer<ResponseBody>();
      final chargeRequests = <Object?>[];
      var offerRequests = 0;

      final adapter = _Adapter((request) {
        if (request.path == '/api/charge') {
          chargeRequests.add(request.data);
          if (chargeRequests.length == 1) {
            firstStatusRequested.complete();
            return firstStatus.future;
          }
          return _payload([
            {
              'music': 'b-updated',
              'transiti': 'creative-b',
              'type': 1,
              'bread': 1,
              'mobile': 0,
            },
            {'music': 'a', 'type': 1, 'bread': 3, 'mobile': 0.45},
          ]);
        }
        if (request.path != '/api/team' ||
            request.uri.queryParameters['worth'] !=
                PSFortunePlacement.tasks.tag) {
          return ResponseBody.fromString('', 204);
        }
        expect(request.uri.queryParameters, {
          'worth': '9a924e0a1fbc48868841274b45c54ced',
          'beautifu': '1',
          'kind': '0',
          'ground': '2.3.1',
          'requirem': '3',
        });
        switch (++offerRequests) {
          case 1:
            return initialOffer.future;
          case 2:
            replacementRequested.complete();
            return replacementResponse.future;
          default:
            return _payload([]);
        }
      });
      final api = FortuneAds(headers: () => headers, adapter: adapter);
      addTearDown(api.close);
      final mediaCalls = <Uri>[];
      final media = MockClient((request) async {
        mediaCalls.add(request.url);
        return http.Response('', 200);
      });
      addTearDown(media.close);
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: media,
        logger: _SilentLog(),
      );
      addTearDown(ads.dispose);
      final trackingEvents = <(PSFortunePlacementEvent, num?)>[];
      ads.setEventReporter((event, placement, {required popup, revenue}) {
        if (placement == PSFortunePlacement.tasks &&
            (event == PSFortunePlacementEvent.taskComplete ||
                event == PSFortunePlacementEvent.revenue)) {
          trackingEvents.add((event, revenue));
        }
      });
      final credited = <String>[];
      var canCreditB = false;
      Future<bool> credit(String id) async {
        if (id == 'b' && !canCreditB) return false;
        credited.add(id);
        return true;
      }

      final startup = ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        payoutTaskCount: 3,
      );
      expect(chargeRequests, isEmpty);
      initialOffer.complete(
        _payload([
          _offer('a', target: 3, mobile: 1.25),
          _offer('b', mobile: 0),
          _offer('c', mobile: -0.10),
          _offer('beyond-list-limit', mobile: 2),
          _offer('invalid-amount', mobile: '3'),
        ]),
      );
      await startup;
      expect(trackingEvents, [
        (PSFortunePlacementEvent.revenue, 1.25),
        (PSFortunePlacementEvent.revenue, 2),
      ]);

      final first = ads.payoutOffers.value.first;
      expect(ads.payoutOffers.value.map((offer) => offer.taskId), [
        'a',
        'b',
        'c',
      ]);
      expect(
        (first.title, first.description, first.target),
        ('Task a', 'Search', 3),
      );
      await ads.reportPayoutImpression(first);
      await ads.reportPayoutClick(first);
      expect(mediaCalls.map((url) => url.path), ['/a/imp', '/a/click']);
      expect(offerRequests, 1);
      expect(ads.payoutOffers.value.map((offer) => offer.rewardId), [
        'a',
        'b',
        'c',
      ]);

      final firstRefresh = ads.verifyPayoutImpressions(
        ads.payoutOffers.value,
        credit,
      );
      await firstStatusRequested.future;
      expect(chargeRequests.single, {
        'leg': ['a', 'b', 'c'],
      });
      firstStatus.complete(
        _payload([
          {'music': 'b', 'type': 0, 'mobile': 0.25},
          {'music': 'c', 'type': 1, 'mobile': 0.15},
          {
            'music': 'a-updated',
            'transiti': 'creative-a',
            'type': 0,
            'bread': 1,
            'rope': 3,
            'dirt': 'https://ads.example.test/a/next',
          },
        ]),
      );
      await firstRefresh;
      final updated = ads.payoutOffers.value.first;
      expect(
        (updated.rewardId, updated.taskId, updated.progress),
        ('a', 'a-updated', 1),
      );
      expect(updated.landingPage.path, '/a/next');
      expect(credited, ['c']);
      expect(offerRequests, 1);
      expect(ads.payoutOffers.value.map((offer) => offer.completed), [
        false,
        false,
        true,
      ]);

      final previousBatch = ads.payoutOffers.value;
      final completion = ads.refreshPayoutTaskStatus(credit);
      final repeatCheck = ads.verifyPayoutImpressions(previousBatch, credit);
      await replacementRequested.future.timeout(const Duration(seconds: 5));
      expect(chargeRequests.last, {
        'leg': ['a-updated', 'b'],
      });
      expect(offerRequests, 2);
      replacementResponse.complete(
        _payload([
          _offer('a-updated'),
          _offer('b-updated'),
          _offer('c'),
          _offer('next', mobile: 0.75),
        ]),
      );
      await Future.wait([completion, repeatCheck]);
      expect(credited, unorderedEquals(['a', 'c']));
      expect(offerRequests, 2);
      expect(ads.payoutOffers.value.single.rewardId, 'next');
      expect(trackingEvents, [
        (PSFortunePlacementEvent.revenue, 1.25),
        (PSFortunePlacementEvent.revenue, 2),
        (PSFortunePlacementEvent.revenue, 0.25),
        (PSFortunePlacementEvent.revenue, 0.15),
        (PSFortunePlacementEvent.taskComplete, null),
        (PSFortunePlacementEvent.revenue, 0.45),
        (PSFortunePlacementEvent.taskComplete, null),
        (PSFortunePlacementEvent.taskComplete, null),
        (PSFortunePlacementEvent.revenue, 0.75),
      ]);
      expect(chargeRequests, hasLength(2));

      final recovered = Completer<PSFortuneRewardRequest>();
      canCreditB = true;
      ads.setRewardHandler((reward) async {
        final accepted = await credit(reward.rewardId);
        recovered.complete(reward);
        return accepted;
      });
      final pending = await recovered.future.timeout(
        const Duration(seconds: 5),
      );
      expect(pending.rewardId, 'b');
      expect(pending.taskId, 'b-updated');
      expect(credited, unorderedEquals(['a', 'b', 'c']));
      expect(chargeRequests, hasLength(2));
      expect(offerRequests, 2);
    },
  );

  test('payout task checks batch only the newly exposed offers', () async {
    const placement = PSFortunePlacement.tasks;
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    final charges = <List<String>>[];
    final firstRequest = Completer<void>();
    final firstResponse = Completer<ResponseBody>();
    final api = FortuneAds(
      headers: () => headers,
      adapter: _Adapter((request) {
        if (request.path == '/api/team') {
          return _payload([_offer('a'), _offer('b'), _offer('c')]);
        }
        final ids = (request.data as Map)['leg'] as List;
        charges.add(ids.cast<String>());
        if (charges.length == 1) {
          firstRequest.complete();
          return firstResponse.future;
        }
        return _payload([
          {'music': 'b', 'type': 0},
        ]);
      }),
    );
    final ads = PSFortuneAds(
      createApi: (_) => api,
      cacheDirectory: () async => throw UnsupportedError('no test cache'),
      logger: _SilentLog(),
    );
    addTearDown(ads.dispose);
    await ads.prefetch(
      headers: headers,
      isOrganicUser: true,
      isNewUser: false,
      payoutTaskCount: 3,
      placements: [placement],
    );
    final [first, offscreen, third] = ads.payoutOffers.value;
    Future<bool> onCompleted(String _) async => false;

    final initialExposure = ads.verifyPayoutImpressions([
      first,
      third,
    ], onCompleted);
    await firstRequest.future.timeout(const Duration(seconds: 3));
    final laterExposure = ads.verifyPayoutImpression(offscreen, onCompleted);
    expect(charges, [
      ['a', 'c'],
    ]);

    firstResponse.complete(
      _payload([
        {'music': 'a', 'type': 0},
        {'music': 'c', 'type': 0},
      ]),
    );
    await Future.wait([initialExposure, laterExposure]);
    expect(charges, [
      ['a', 'c'],
      ['b'],
    ]);
  });
}

Map<String, Object> _offer(String id, {int target = 1, Object? mobile}) => {
  'master': target,
  'stuff': {
    'animal': 'Task $id',
    'working': 'Search',
    'transiti': 'creative-$id',
    'music': id,
    'mobile': ?mobile,
    'dirt': 'https://ads.example.test/$id/landing',
    'drive': {
      'anywhere': 'https://ads.example.test/$id/imp',
      'dirt': 'https://ads.example.test/$id/click',
    },
  },
};

ResponseBody _payload(List<Map<String, Object>> rows) =>
    ResponseBody.fromString(
      jsonEncode({'stay': 200, 'pizza': rows}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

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

class _SilentLog extends PSFortuneAdsLog {
  @override
  Future<void> write(Map<String, Object?> fields) async {}
}
