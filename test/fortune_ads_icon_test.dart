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

import 'fixtures/fortune_ad_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'caches six preloads and refreshes only the icon returning from landing',
    () async {
      const iconTags = {
        PSFortunePlacement.homeIcon: 'b94073dd374446d383121aa5718db192',
        PSFortunePlacement.wheelIcon: '2545e9556c5a4b51aa0bae5ffddd7d91',
        PSFortunePlacement.quizIcon: '00e48e61734a40fa8e884b045bf70e35',
      };
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
        appVersion: '1.0.6',
      );
      const fixtureHost = 'ads.example.test';
      const home = PSFortunePlacement.homeIcon;
      const wheel = PSFortunePlacement.wheelIcon;
      final placementsByTag = iconTags.map(
        (placement, tag) => MapEntry(tag, placement),
      );
      final pixel = base64Decode(fortunePngBase64);
      final popup = base64Decode(fortuneAnimatedGifBase64);
      final directory = await Directory.systemTemp.createTemp('fortune-icons-');
      addTearDown(() => directory.delete(recursive: true));
      var emptyHomeOffer = false;
      final adapter = _RecordingAdapter((request) {
        final placement = placementsByTag[request.uri.queryParameters['worth']];
        if (placement == null || placement == wheel) {
          return ResponseBody.fromString('', 204);
        }
        final fixtureUrl = 'https://$fixtureHost/${placement.name}';
        final offer = {
          'stuff': {
            'music': 'task-${placement.name}',
            'peace': placement == home ? 0 : 1,
            'mobile': 15,
            'dirt': '$fixtureUrl/landing',
            'feel': {'while': '$fixtureUrl/icon.png'},
            'picture': {'while': '$fixtureUrl/banner.png'},
            'confusio': {'while': '$fixtureUrl/popup'},
            'drive': {
              'anywhere': '$fixtureUrl/impression',
              'dirt': '$fixtureUrl/click',
            },
          },
        };
        return ResponseBody.fromString(
          jsonEncode({
            'stay': 200,
            'pizza': [if (placement != home || !emptyHomeOffer) offer],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = FortuneAds(headers: () => headers, adapter: adapter);
      addTearDown(api.close);
      final mediaRequests = <http.Request>[];
      final media = MockClient((request) async {
        mediaRequests.add(request);
        final file = request.url.pathSegments.last;
        return switch (file) {
          'icon.png' => http.Response.bytes(
            pixel,
            200,
            headers: {'content-type': 'image/png'},
          ),
          'popup' => http.Response.bytes(popup, 200),
          _ => http.Response('tracked', 200),
        };
      });
      addTearDown(media.close);
      final log = _RecordingLog();
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: media,
        logger: log,
      );

      final enabled = PSFortunePlacement.values.where(
        (placement) => placement != PSFortunePlacement.wheelBanner,
      );
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        placements: enabled,
      );
      expect(adapter.requests, hasLength(6));
      expect(
        adapter.requests.map((request) => request.uri.queryParameters['worth']),
        unorderedEquals(enabled.map((placement) => placement.tag)),
      );
      expect(adapter.requests.map((request) => request.uri.origin).toSet(), {
        'https://cr2u59.piggywalletspinfunpro.com',
      });
      expect(
        adapter.requests.map(
          (request) => request.uri.queryParameters['ground'],
        ),
        everyElement('1.0.6'),
      );

      final iconRequests = adapter.requests.where(
        (request) =>
            placementsByTag.containsKey(request.uri.queryParameters['worth']),
      );
      expect(
        iconRequests.map((request) => request.uri.queryParameters['worth']),
        unorderedEquals(iconTags.values),
      );
      for (final request in iconRequests) {
        expect(request.method, 'POST');
        expect(request.uri.path, '/api/team');
        expect(request.uri.queryParameters, {
          'worth': request.uri.queryParameters['worth'],
          'beautifu': '1',
          'kind': '0',
          'ground': '1.0.6',
          'requirem': '1',
        });
        expect(request.data, isNull);
      }
      expect(
        adapter.requests
            .map((request) => '${request.method} ${request.uri.path}')
            .toSet(),
        {'POST /api/team'},
      );

      final filled = iconTags.keys.where((placement) => placement != wheel);
      for (final placement in filled) {
        final creative = ads.creative(placement).value;
        expect(creative, isNotNull, reason: placement.name);
        final fixtureUrl = 'https://$fixtureHost/${placement.name}';
        expect(creative!.imageBytes, orderedEquals(pixel));
        expect(creative.taskId, 'task-${placement.name}');
        expect(
          creative.popupImageBytes,
          placement == home ? orderedEquals(popup) : isNull,
        );
        expect(creative.landingPage, Uri.parse('$fixtureUrl/landing'));
        expect(creative.impressionUrl, Uri.parse('$fixtureUrl/impression'));
        expect(creative.clickUrl, Uri.parse('$fixtureUrl/click'));
      }
      expect(ads.creative(wheel).value, isNull);
      expect(log.entries.where((entry) => entry['placement'] == wheel.name), [
        {
          'event': 'noFill',
          'source': 'offer',
          'placement': wheel.name,
          'status': 204,
        },
      ]);

      emptyHomeOffer = true;
      final displayed = ads.creative(home).value!;
      await ads.reportImpression(displayed);
      expect(adapter.requests, hasLength(6));
      expect(ads.creative(home).value, same(displayed));
      await ads.reportClick(displayed);
      expect(
        mediaRequests.map((request) => '${request.method} ${request.url}'),
        unorderedEquals([
          for (final placement in filled)
            'GET https://$fixtureHost/${placement.name}/icon.png',
          'GET https://$fixtureHost/${home.name}/popup',
          'GET https://$fixtureHost/${home.name}/impression',
          'GET https://$fixtureHost/${home.name}/click',
        ]),
      );

      const quiz = PSFortunePlacement.quizIcon;
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        placements: enabled,
      );
      expect(adapter.requests, hasLength(6));
      expect(ads.creative(quiz).value?.taskId, 'task-${quiz.name}');
      expect(ads.creative(home).value, same(displayed));

      final landing = ads.beginCreativeClick(displayed)!;
      ads.markLandingOpened(landing);
      expect(adapter.requests, hasLength(6));
      await ads.finishLanding(landing);
      final offerRequests = adapter.requests.where(
        (request) => request.uri.path == '/api/team',
      );
      expect(offerRequests, hasLength(7));
      expect(offerRequests.last.uri.queryParameters['worth'], home.tag);
      expect(ads.creative(home).value, isNull);
      expect(ads.creative(quiz).value?.taskId, 'task-${quiz.name}');
    },
  );

  test('successful HTTP responses can leave an offer hidden', () async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    const host = 'https://ads.example.test';
    const home = PSFortunePlacement.homeIcon;
    const quiz = PSFortunePlacement.quizIcon;
    const wheel = PSFortunePlacement.wheelIcon;
    const tasks = PSFortunePlacement.tasks;
    const malformedBanner = PSFortunePlacement.quizRewardBanner;
    const resetBanner = PSFortunePlacement.wheelRewardBanner;
    const noFillBanner = PSFortunePlacement.wheelBanner;
    const placements = [
      home,
      quiz,
      wheel,
      tasks,
      malformedBanner,
      resetBanner,
      noFillBanner,
    ];
    final placementsByTag = {
      for (final placement in placements) placement.tag: placement,
    };
    final directory = await Directory.systemTemp.createTemp('fortune-bad-pop-');
    addTearDown(() => directory.delete(recursive: true));
    final adapter = _RecordingAdapter((request) {
      final placement = placementsByTag[request.uri.queryParameters['worth']];
      if (placement == null || placement == noFillBanner) {
        return ResponseBody.fromString('', 204);
      }
      if (placement == resetBanner) {
        return ResponseBody.fromString('', 205);
      }
      if (placement == malformedBanner) {
        return ResponseBody.fromString(
          '{"stuff":',
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      final base = '$host/${placement.name}';
      return ResponseBody.fromString(
        jsonEncode({
          'stay': 200,
          'pizza': [
            if (placement.isIcon)
              {
                'stuff': {
                  'music': 'task-${placement.name}',
                  'peace': 0,
                  'dirt': '$base/landing',
                  'feel': {'while': '$base/icon.png'},
                  'confusio': {
                    'while': placement == home ? null : '$base/popup.webp',
                  },
                },
              },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final api = FortuneAds(headers: () => headers, adapter: adapter);
    final log = _RecordingLog();
    final icon = base64Decode(fortunePngBase64);
    final ads = PSFortuneAds(
      createApi: (_) => api,
      cacheDirectory: () async => directory,
      mediaClient: MockClient(
        (request) async => switch (request.url.path) {
          '/quizIcon/popup.webp' => http.Response('Unavailable', 404),
          '/wheelIcon/popup.webp' => http.Response(
            'Invalid WebP',
            200,
            headers: {'content-type': 'image/webp'},
          ),
          _ => http.Response.bytes(icon, 200),
        },
      ),
      logger: log,
    );
    addTearDown(ads.dispose);

    await ads.prefetch(headers: headers, isOrganicUser: true, isNewUser: false);

    final offerRequests = adapter.requests.where(
      (request) =>
          placementsByTag.containsKey(request.uri.queryParameters['worth']),
    );
    expect(
      offerRequests.map(
        (request) => (request.uri.path, request.uri.queryParameters['worth']),
      ),
      unorderedEquals([
        for (final placement in placements) ('/api/team', placement.tag),
        ('/api/team', malformedBanner.tag),
      ]),
    );
    final homeOffer = ads.creative(home).value;
    expect(homeOffer, isNotNull);
    expect(homeOffer!.imageBytes, orderedEquals(icon));
    expect(homeOffer.popupImageBytes, isNull);
    expect(homeOffer.landingPage, Uri.parse('$host/${home.name}/landing'));
    for (final placement in [
      quiz,
      wheel,
      malformedBanner,
      resetBanner,
      noFillBanner,
    ]) {
      expect(ads.creative(placement).value, isNull, reason: placement.name);
    }
    expect(ads.payoutOffers.value, isEmpty);
    expect(
      log.entries
          .where((entry) => entry['source'] == 'offer')
          .map((entry) => (entry['placement'], entry['reason'])),
      containsAll([
        (quiz.name, 'popup_image_unavailable'),
        (wheel.name, 'popup_image_unavailable'),
      ]),
    );
    expect(
      log.entries,
      contains(
        predicate<Map<String, Object?>>((entry) {
          return entry['placement'] == quiz.name &&
              entry['source'] == 'image' &&
              entry['status'] == 404;
        }),
      ),
    );
    expect(
      log.entries,
      contains(
        predicate<Map<String, Object?>>((entry) {
          return entry['placement'] == wheel.name &&
              entry['reason'] == 'decode_failed';
        }),
      ),
    );
  });

  test('failed offers retry immediately once without a pending file', () async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    const statuses = {
      PSFortunePlacement.homeIcon: 203,
      PSFortunePlacement.quizIcon: 204,
      PSFortunePlacement.wheelIcon: 205,
      PSFortunePlacement.tasks: 0,
      PSFortunePlacement.quizRewardBanner: 403,
      PSFortunePlacement.wheelRewardBanner: 503,
      PSFortunePlacement.wheelBanner: 200,
    };
    final directory = await Directory.systemTemp.createTemp('fortune-startup-');
    addTearDown(() => directory.delete(recursive: true));
    final statusesByTag = statuses.map(
      (placement, status) => MapEntry(placement.tag, status),
    );
    final adapter = _RecordingAdapter((request) {
      final tag = request.uri.queryParameters['worth']!;
      final status = statusesByTag[tag]!;
      if (status == 0) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'test connection failure',
        );
      }
      if (status == 200) {
        return ResponseBody.fromString('{"stay":200,"pizza":[]}', 200);
      }
      return ResponseBody.fromString('', status);
    });
    final api = FortuneAds(headers: () => headers, adapter: adapter);
    final log = _RecordingLog();
    final ads = PSFortuneAds(
      createApi: (_) => api,
      cacheDirectory: () async => directory,
      logger: log,
    );
    addTearDown(ads.dispose);

    await ads.prefetch(
      headers: headers,
      isOrganicUser: true,
      isNewUser: false,
      placements: statuses.keys,
    );
    Iterable<String?> requestedTags() =>
        adapter.requests.map((request) => request.uri.queryParameters['worth']);
    final retriedTags = [
      PSFortunePlacement.homeIcon.tag,
      PSFortunePlacement.tasks.tag,
      PSFortunePlacement.quizRewardBanner.tag,
      PSFortunePlacement.wheelRewardBanner.tag,
    ];
    final expected = [...statusesByTag.keys, ...retriedTags];
    expect(requestedTags(), unorderedEquals(expected));
    expect(log.entries.where((row) => row['event'] == 'retry'), hasLength(4));
    expect(await _startupRetryFiles(directory), isEmpty);
    ads.setAppForeground(false);
    ads.setAppForeground(true);
    await Future<void>.delayed(Duration.zero);
    expect(requestedTags(), unorderedEquals(expected));
    for (final placement in statuses.keys) {
      expect(ads.creative(placement).value, isNull, reason: placement.name);
    }
    expect(ads.payoutOffers.value, isEmpty);
  });

  test(
    'an immediate retry publishes the returned payout task during prefetch',
    () async {
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-startup-',
      );
      addTearDown(() => directory.delete(recursive: true));
      var attempts = 0;
      final adapter = _RecordingAdapter((_) {
        if (++attempts == 1) return ResponseBody.fromString('', 503);
        return ResponseBody.fromString(
          jsonEncode({
            'stay': 200,
            'pizza': [
              {
                'stuff': {
                  'music': 'retried-task',
                  'dirt': 'https://example.test/landing',
                },
              },
            ],
          }),
          200,
        );
      });
      final ads = PSFortuneAds(
        createApi: (_) => FortuneAds(headers: () => headers, adapter: adapter),
        cacheDirectory: () async => directory,
        logger: _RecordingLog(),
      );
      addTearDown(ads.dispose);
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
        placements: const [PSFortunePlacement.tasks],
      );
      expect(adapter.requests.map((r) => r.uri.queryParameters['worth']), [
        PSFortunePlacement.tasks.tag,
        PSFortunePlacement.tasks.tag,
      ]);
      expect(ads.payoutOffers.value.single.taskId, 'retried-task');
      expect(await _startupRetryFiles(directory), isEmpty);
    },
  );

  test('preserves GIF, WebP and JPEG icon bytes without a POP URL', () async {
    const headers = FortuneAdsHeaders(
      packageName: 'example.test',
      userId: 'test-user',
      advertisingId: 'test-ad-id',
      countryCode: 'US',
      networkType: 1,
    );
    const fixtureHost = 'https://ads.example.test';
    final imageBytes = {
      PSFortunePlacement.homeIcon: base64Decode(fortuneAnimatedGifBase64),
      PSFortunePlacement.quizIcon: base64Decode(fortuneAnimatedWebpBase64),
      PSFortunePlacement.wheelIcon: base64Decode(fortuneJpegBase64),
    };
    final placementsByTag = {
      for (final placement in imageBytes.keys) placement.tag: placement,
    };
    final directory = await Directory.systemTemp.createTemp('fortune-formats-');
    addTearDown(() => directory.delete(recursive: true));

    final adapter = _RecordingAdapter((request) {
      final placement = placementsByTag[request.uri.queryParameters['worth']];
      if (placement == null) return ResponseBody.fromString('', 204);
      return ResponseBody.fromString(
        jsonEncode({
          'stay': 200,
          'pizza': [
            {
              'stuff': {
                'transiti': placement.name,
                'music': 'task-${placement.name}',
                'peace': 0,
                'dirt': '$fixtureHost/landing',
                'feel': {'while': '$fixtureHost/media/${placement.name}'},
                'confusio': {'while': null},
              },
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final api = FortuneAds(headers: () => headers, adapter: adapter);
    addTearDown(api.close);
    final downloads = <String>[];
    final bytesByPath = {
      for (final entry in imageBytes.entries)
        '/media/${entry.key.name}': entry.value,
    };
    final media = MockClient((request) async {
      downloads.add(request.url.path);
      return http.Response.bytes(
        bytesByPath[request.url.path]!,
        200,
        headers: {'content-type': 'application/octet-stream'},
      );
    });
    addTearDown(media.close);

    // Separate service instances exercise download and reuse from disk.
    for (var startup = 0; startup < 2; startup++) {
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: media,
        logger: _RecordingLog(),
      );
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
      );
      for (final entry in imageBytes.entries) {
        final offer = ads.creative(entry.key).value;
        expect(offer, isNotNull, reason: entry.key.name);
        expect(
          offer!.imageBytes,
          orderedEquals(entry.value),
          reason: entry.key.name,
        );
        expect(offer.popupImageBytes, isNull, reason: entry.key.name);
        expect(
          offer.landingPage,
          Uri.parse('$fixtureHost/landing'),
          reason: entry.key.name,
        );
      }
      expect(downloads, unorderedEquals(bytesByPath.keys));
    }
  });

  test(
    'parses rotated icon task details independently of server reward amounts',
    () async {
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final directory = await Directory.systemTemp.createTemp(
        'fortune-status-',
      );
      addTearDown(() => directory.delete(recursive: true));
      late Map<String, Object?> task;
      final adapter = _RecordingAdapter((request) {
        if (request.uri.path != '/api/charge') {
          return ResponseBody.fromString('', 204);
        }
        return ResponseBody.fromString(
          jsonEncode({
            'stay': 200,
            'pizza': [task],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = FortuneAds(headers: () => headers, adapter: adapter);
      addTearDown(api.close);
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        logger: _RecordingLog(),
      );
      const placement = PSFortunePlacement.homeIcon;
      final revenues = <num?>[];
      ads.setEventReporter((event, source, {required popup, revenue}) {
        if (event == PSFortunePlacementEvent.revenue && source == placement) {
          revenues.add(revenue);
        }
      });
      await ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
      );

      const nextLandingPage = 'https://ads.example.test/next';
      for (final (type, mobile, expectedCompleted) in [
        (1, 15, true),
        (0, 15, false),
        (1, '15', true),
        (1, null, true),
      ]) {
        task = {
          'type': type,
          'mobile': mobile,
          'music': 'updated-task-id',
          'dirt': nextLandingPage,
        };
        final status = await ads.queryIconTaskStatus(
          'original-task-id',
          placement: placement,
        );
        expect(status!.completed, expectedCompleted);
        expect(status.nextTaskId, 'updated-task-id');
        expect(status.nextLandingPage, Uri.parse(nextLandingPage));
      }

      task = {'type': 0, 'music': ' ', 'dirt': 'file:///test'};
      final pending = await ads.queryIconTaskStatus('updated-task-id');
      expect(pending!.nextTaskId, isNull);
      expect(pending.nextLandingPage, isNull);
      task = {'type': '1', 'mobile': 15};
      expect(
        await ads.queryIconTaskStatus('updated-task-id', placement: placement),
        isNull,
      );
      expect(revenues, [15, 15, 15]);

      final charge = adapter.requests
          .where((request) => request.uri.path == '/api/charge')
          .last;
      expect(charge.method, 'POST');
      expect(charge.data, {
        'leg': ['updated-task-id'],
      });
    },
  );

  test(
    'reward popup reuses its preload and refills after the landing returns',
    () async {
      const placement = PSFortunePlacement.wheelRewardBanner;
      const headers = FortuneAdsHeaders(
        packageName: 'example.test',
        userId: 'test-user',
        advertisingId: 'test-ad-id',
        countryCode: 'US',
        networkType: 1,
      );
      final pixel = base64Decode(fortunePngBase64);
      final directory = await Directory.systemTemp.createTemp(
        'fortune-refresh-',
      );
      addTearDown(() => directory.delete(recursive: true));

      ResponseBody jsonResponse(
        Map<String, Object?> payload, {
        int statusCode = 200,
      }) => ResponseBody.fromString(
        jsonEncode(payload),
        statusCode,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

      ResponseBody offer(String id) => jsonResponse({
        'stay': 200,
        'pizza': [
          {
            'stuff': {
              'transiti': 'creative-$id',
              'music': 'task-$id',
              'dirt': 'https://ads.example.test/$id/landing',
              'picture': {'while': 'https://ads.example.test/$id/banner.png'},
            },
          },
        ],
      });

      var bannerRequests = 0;
      final preloadStarted = Completer<void>();
      final preloadResponse = Completer<ResponseBody>();
      final refillStarted = Completer<void>();
      final refillResponse = Completer<ResponseBody>();
      const completedTask = {'music': 'updated-status-id', 'type': 1};
      ResponseBody completedStatusResponse() => jsonResponse({
        'stay': 200,
        'pizza': [completedTask],
      });
      ResponseBody? statusResponse;
      final adapter = _RecordingAdapter((request) {
        if (request.uri.path == '/api/charge') {
          return statusResponse ?? completedStatusResponse();
        }
        if (request.uri.path != '/api/team' ||
            request.uri.queryParameters['worth'] != placement.tag) {
          return ResponseBody.fromString('', 204);
        }
        expect(request.method, 'POST');
        expect(request.uri.queryParameters['requirem'], '1');
        switch (++bannerRequests) {
          case 1:
            preloadStarted.complete();
            return preloadResponse.future;
          case 2:
            refillStarted.complete();
            return refillResponse.future;
          default:
            return ResponseBody.fromString('', 204);
        }
      });
      final api = FortuneAds(headers: () => headers, adapter: adapter);
      addTearDown(api.close);
      final media = MockClient((_) async => http.Response.bytes(pixel, 200));
      addTearDown(media.close);
      final ads = PSFortuneAds(
        createApi: (_) => api,
        cacheDirectory: () async => directory,
        mediaClient: media,
        logger: _RecordingLog(),
      );

      final prefetch = ads.prefetch(
        headers: headers,
        isOrganicUser: true,
        isNewUser: false,
      );
      await preloadStarted.future.timeout(const Duration(seconds: 3));
      expect(bannerRequests, 1);
      expect(ads.creative(placement).value, isNull);

      preloadResponse.complete(offer('a'));
      await prefetch;
      final first = ads.creative(placement).value!;
      expect(first.taskId, 'task-a');

      expect(bannerRequests, 1);
      expect(ads.creative(placement).value, same(first));

      final landing = ads.beginCreativeClick(first)!;
      ads.markLandingOpened(landing);
      expect(bannerRequests, 1);
      final refill = ads.finishLanding(landing);
      await refillStarted.future.timeout(const Duration(seconds: 3));
      expect(bannerRequests, 2);
      expect(ads.creative(placement).value, isNull);

      refillResponse.complete(offer('b'));
      await refill;
      final second = ads.creative(placement).value!;
      expect(second.taskId, 'task-b');
      expect(
        second.landingPage,
        Uri.parse('https://ads.example.test/b/landing'),
      );

      expect(ads.beginCreativeClick(first), isNull);
      expect(ads.creative(placement).value, same(second));
      expect(bannerRequests, 2);

      expect(await ads.queryTaskStatus(first), isTrue);
      expect(
        await ads.queryTaskStatus(
          PSFortuneCreative(
            placement: placement,
            imageBytes: pixel,
            landingPage: first.landingPage,
            title: '',
          ),
        ),
        isFalse,
      );
      final statusRequests = adapter.requests.where(
        (request) => request.uri.path == '/api/charge',
      );
      expect(statusRequests, hasLength(2));
      for (final request in statusRequests) {
        expect(request.method, 'POST');
        expect(request.uri.queryParameters, isEmpty);
        expect(request.data, {
          'leg': ['task-a'],
        });
      }

      for (final (reason, response) in [
        ('no content', ResponseBody.fromString('', 204)),
        ('HTTP failure', ResponseBody.fromString('', 500)),
        (
          'unexpected HTTP success status',
          jsonResponse({
            'stay': 200,
            'pizza': [completedTask],
          }, statusCode: 201),
        ),
        (
          'business failure',
          jsonResponse({
            'stay': 500,
            'pizza': [completedTask],
          }),
        ),
        (
          'incomplete task',
          jsonResponse({
            'stay': 200,
            'pizza': [
              {'music': 'updated-status-id', 'type': 0},
            ],
          }),
        ),
        (
          'malformed task',
          jsonResponse({
            'stay': 200,
            'pizza': [
              {'type': '1'},
            ],
          }),
        ),
        (
          'multiple tasks for one requested ID',
          jsonResponse({
            'stay': 200,
            'pizza': [completedTask, completedTask],
          }),
        ),
      ]) {
        statusResponse = response;
        expect(await ads.queryTaskStatus(first), isFalse, reason: reason);
      }
      expect(ads.creative(placement).value, same(second));
    },
  );
}

Future<List<File>> _startupRetryFiles(Directory directory) => directory
    .list(recursive: true)
    .where(
      (entry) =>
          entry is File &&
          entry.uri.pathSegments.last == 'pending_retries.json',
    )
    .cast<File>()
    .toList();

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingLog extends PSFortuneAdsLog {
  final entries = <Map<String, Object?>>[];

  @override
  Future<void> write(Map<String, Object?> fields) async => entries.add(fields);
}
