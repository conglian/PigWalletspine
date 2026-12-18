import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_ads/fortune_ads.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/ps_WebKitView.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_landing.dart';

import 'fixtures/fortune_ad_images.dart';
import 'fixtures/fortune_browser.dart';
import 'fixtures/fortune_webview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final external in [false, true]) {
    for (final placement in [
      PSFortunePlacement.homeIcon,
      PSFortunePlacement.quizIcon,
      PSFortunePlacement.wheelIcon,
      PSFortunePlacement.quizRewardBanner,
      PSFortunePlacement.wheelRewardBanner,
      PSFortunePlacement.tasks,
    ]) {
      testWidgets(
        '${placement.name} checks once per return with h5_open=${external ? 1 : 0}',
        (tester) async {
          final browser = FortuneBrowser();
          if (!external) FortuneWebView();
          final navigator = GlobalKey<NavigatorState>();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpWidget(
            MaterialApp(navigatorKey: navigator, home: const SizedBox()),
          );
          final payout = placement == PSFortunePlacement.tasks;
          // Flutter uses the engine to decode creative images.
          final fixture = (await tester.runAsync(
            () => _Fixture.create(
              placement: placement,
              memoryOnly: true,
              payoutTaskCount: payout ? 2 : 1,
            ),
          ))!;
          final ads = fixture.ads..openLandingExternally = external;
          final lifecycle = AppLifecycleListener(
            onHide: () => ads.setAppForeground(false),
            onResume: () => ads.setAppForeground(true),
          );
          addTearDown(lifecycle.dispose);

          Future<void> visit(PSFortuneLandingSession session) async {
            final beforeChecks = fixture.statusRequests.length;
            final beforeOffers = fixture.offerRequests;
            late Future<void> opening;
            await tester.runAsync(() async {
              opening = openPSFortuneLanding(
                navigator: navigator.currentState!,
                ads: ads,
                session: session,
                title: 'Test offer',
                onCompleted: (reward) async {
                  fixture.rewardRequests.add(reward);
                  return true;
                },
              );
              await Future<void>.delayed(Duration.zero);
            });
            await tester.pumpAndSettle();
            if (external) {
              expect(browser.launched.last, session.landingPage);
              expect(find.byType(PSWebkitview), findsNothing);
              leaveForBrowser(tester);
            } else {
              expect(browser.launched, isEmpty);
              expect(find.byType(PSWebkitview), findsOneWidget);
              // A plain foreground transition leaves the WebView open.
              leaveForBrowser(tester);
              returnFromBrowser(tester);
            }
            await tester.pumpAndSettle();
            expect(fixture.statusRequests, hasLength(beforeChecks));
            expect(fixture.offerRequests, beforeOffers);
            if (external) {
              returnFromBrowser(tester);
            } else {
              await tester.tap(find.byIcon(Icons.arrow_back));
            }
            await tester.pumpAndSettle();
            await tester.runAsync(
              () => opening.timeout(const Duration(seconds: 5)),
            );
            expect(find.byType(PSWebkitview), findsNothing);
            expect(fixture.statusRequests, hasLength(beforeChecks + 1));
            expect(fixture.statusRequests.last, [session.taskId]);
          }

          fixture.status = [_status(type: 0, progress: 3)];
          await visit(
            payout
                ? ads.beginPayoutClick(ads.payoutOffers.value.first)!
                : ads.beginCreativeClick(ads.creative(placement).value!)!,
          );
          leaveForBrowser(tester);
          returnFromBrowser(tester);
          await tester.pumpAndSettle();
          expect(fixture.statusRequests, [
            [_taskId],
          ]);
          expect(fixture.rewardRequests, isEmpty);
          expect(fixture.offerPlacementRequests, [
            placement.tag,
            if (!payout) placement.tag,
          ]);
          if (!payout) return;

          final [first, second] = ads.payoutOffers.value;
          expect(first.progress, 3);
          fixture.status = [_status(type: 1, progress: 10)];
          await visit(ads.beginPayoutClick(first)!);
          expect(ads.payoutOffers.value.first.completed, isTrue);
          expect(ads.payoutOffers.value.last, same(second));
          expect(fixture.offerRequests, 1);
          fixture.status = [
            _status(
              type: 1,
              taskId: 'second-task',
              creativeId: 'second-creative',
              progress: 10,
            ),
          ];
          await visit(ads.beginPayoutClick(second)!);
          expect(fixture.offerRequests, 2);
          expect(ads.payoutOffers.value.single.taskId, 'replacement-task');
          expect(fixture.rewardRequests.map((reward) => reward.taskId), [
            _taskId,
            'second-task',
          ]);
        },
      );
    }
  }

  test('a completed first impression credits exactly once', () async {
    final fixture = await _Fixture.create();
    final ads = fixture.ads;
    final creative = ads.creative(_bannerPlacement).value!;
    fixture.status = [_status(type: 1)];

    await Future.wait([
      ads.reportImpression(creative),
      ads.verifyCreativeImpression(
        creative,
        rewardStage: 2,
        rewardAmount: 0.02,
      ),
    ]);
    await ads.verifyCreativeImpression(
      creative,
      rewardStage: 2,
      rewardAmount: 0.01,
    );

    expect(fixture.rewardRequests.single.rewardId, _taskId);
    expect(fixture.rewardRequests.single.rewardAmount, 0.02);
    expect(fixture.statusRequests, [
      [_taskId],
      [_taskId],
    ]);
    expect(fixture.offerRequests, 1);
    expect(ads.creative(_bannerPlacement).value, same(creative));
  });

  testWidgets('only the failed offer refill retries once immediately', (
    tester,
  ) async {
    const placement = PSFortunePlacement.tasks;
    final creating = _Fixture.create(placement: placement, memoryOnly: true);
    await tester.pump(Duration.zero);
    final fixture = await creating;
    final ads = fixture.ads;
    final offer = ads.payoutOffers.value.single;
    fixture.failOfferRefill = true;
    fixture.failTaskStatus = true;

    final exposure = Future.wait([
      ads.reportPayoutImpression(offer),
      ads.verifyPayoutImpression(offer, (_) async => false),
    ]);
    await tester.pump(Duration.zero);
    await exposure;
    expect(fixture.offerRequests, 1);
    expect(ads.payoutOffers.value.single, same(offer));

    await tester.pump(const Duration(seconds: 30));
    expect(fixture.offerRequests, 1);
    expect(fixture.statusRequests, [
      [_taskId],
    ]);

    fixture.failTaskStatus = false;
    fixture.status = [_status(type: 1, progress: 10)];
    final completed = <String>[];
    final refreshing = ads.verifyPayoutImpression(offer, (id) async {
      completed.add(id);
      return true;
    });
    await tester.pump(Duration.zero);
    await refreshing;
    expect(fixture.offerRequests, 3);
    await tester.pump(const Duration(seconds: 30));

    expect(fixture.offerRequests, 3);
    expect(fixture.statusRequests, [
      [_taskId],
      [_taskId],
    ]);
    expect(completed, [_taskId]);
  });

  test('foreground does not recheck the previously exposed creative', () async {
    final fixture = await _Fixture.create();
    final ads = fixture.ads;
    final creative = ads.creative(_bannerPlacement).value!;
    ads.setAppForeground(false);
    ads.setAppForeground(true);

    await ads.verifyCreativeImpression(
      creative,
      rewardStage: 1,
      rewardAmount: 0.7,
      rewardConfigKey: 'cash_fa_taskreward',
    );
    expect(fixture.statusRequests, [
      [_taskId],
    ]);
    expect(fixture.rewardRequests, isEmpty);

    ads.setAppForeground(false);
    fixture.status = [
      _status(
        type: 1,
        taskId: 'rotated-task',
        creativeId: 'replacement-creative',
      ),
    ];
    ads.setAppForeground(true);
    await Future<void>.delayed(Duration.zero);
    expect(fixture.statusRequests, [
      [_taskId],
    ]);
    expect(fixture.rewardRequests, isEmpty);
    expect(fixture.offerRequests, 1);

    expect(ads.creative(_bannerPlacement).value, same(creative));

    final landing = ads.beginCreativeClick(creative)!;
    ads.markLandingOpened(landing);
    await ads.finishLanding(landing);
    expect(fixture.offerRequests, 2);

    final replacement = ads.creative(_bannerPlacement).value!;
    await ads.verifyCreativeImpression(
      replacement,
      rewardStage: 1,
      rewardAmount: 0.7,
      rewardConfigKey: 'cash_fa_taskreward',
    );
    final credited = fixture.rewardRequests.single;
    expect(fixture.statusRequests, [
      [_taskId],
      [_taskId],
      ['replacement-task'],
    ]);
    expect(credited.rewardId, 'replacement-task');
    expect(credited.taskId, 'rotated-task');
    expect(credited.rewardStage, 1);
    expect(credited.rewardAmount, 0.7);
    expect(credited.rewardConfigKey, 'cash_fa_taskreward');

    await ads.verifyCreativeImpression(replacement, rewardStage: 2);
    expect(fixture.rewardRequests, hasLength(1));
    expect(fixture.statusRequests.last, ['rotated-task']);
  });

  test('a mismatched creative status cannot credit an impression', () async {
    final fixture = await _Fixture.create();
    final ads = fixture.ads;
    final creative = ads.creative(_bannerPlacement).value!;
    fixture.status = [
      _status(type: 1, taskId: 'unrelated-task', creativeId: 'other-creative'),
    ];
    await ads.verifyCreativeImpression(creative);
    expect(fixture.rewardRequests, isEmpty);

    fixture.status = [_status(type: 1)];
    await ads.verifyCreativeImpression(creative);
    expect(fixture.rewardRequests.map((reward) => reward.rewardId), [_taskId]);
  });

  test('foreground does not queue another ongoing impression check', () async {
    final firstRequest = Completer<void>();
    final firstResponse = Completer<List<Map<String, Object>>>();
    final fixture = await _Fixture.create();
    final ads = fixture.ads;
    final creative = ads.creative(_bannerPlacement).value!;
    fixture.nextStatusResponse = () {
      firstRequest.complete();
      return firstResponse.future;
    };

    final exposure = ads.verifyCreativeImpression(creative);
    await firstRequest.future.timeout(const Duration(seconds: 5));
    ads.setAppForeground(false);
    fixture.status = [_status(type: 1)];
    ads.setAppForeground(true);
    firstResponse.complete([_status(type: 0)]);

    await exposure;
    await Future<void>.delayed(Duration.zero);
    expect(fixture.statusRequests, [
      [_taskId],
    ]);
    expect(fixture.rewardRequests, isEmpty);
  });

  test(
    'foreground and external close share one in-flight check and scoped refill',
    () async {
      const untouched = PSFortunePlacement.quizRewardBanner;
      final fixture = await _Fixture.create(otherPlacements: [untouched]);
      final ads = fixture.ads;
      final creative = ads.creative(_bannerPlacement).value!;
      final session = ads.beginCreativeClick(
        creative,
        rewardStage: 2,
        rewardAmount: 0.02,
        rewardConfigKey: 'cash_fa_taskreward',
      )!;
      ads.markLandingOpened(session);

      final started = Completer<void>();
      final response = Completer<List<Map<String, Object>>>();
      fixture.nextStatusResponse = () {
        started.complete();
        return response.future;
      };
      ads.setAppForeground(false);
      ads.setAppForeground(true);
      ads.setAppForeground(true);
      await started.future.timeout(const Duration(seconds: 5));

      final finishing = ads.finishLanding(session, fromExternalReturn: true);
      expect(fixture.statusRequests, [
        [_taskId],
      ]);
      expect(fixture.offerRequests, 1);
      response.complete([_status(type: 1)]);
      await finishing;
      await ads.finishLanding(session, fromExternalReturn: true);

      final credited = fixture.rewardRequests.single;
      expect(credited.rewardId, session.rewardId);
      expect(credited.taskId, session.taskId);
      expect(credited.rewardStage, 2);
      expect(credited.rewardAmount, 0.02);
      expect(fixture.statusRequests, [
        [_taskId],
      ]);
      expect(fixture.offerPlacementRequests, hasLength(3));
      expect(
        fixture.offerPlacementRequests.take(2),
        unorderedEquals([_bannerPlacement.tag, untouched.tag]),
      );
      expect(fixture.offerPlacementRequests.last, _bannerPlacement.tag);
      expect(ads.creative(_bannerPlacement).value?.taskId, 'replacement-task');
    },
  );

  test(
    'a second background trip checks the original landing with its updated ID',
    () async {
      final fixture = await _Fixture.create();
      final ads = fixture.ads;
      final current = ads.creative(_bannerPlacement);
      final landing = ads.beginCreativeClick(current.value!)!;
      ads.markLandingOpened(landing);

      Future<void> resumeAndWaitForRefill() async {
        final refreshed = Completer<void>();
        void didRefresh() {
          if (current.value?.taskId == 'replacement-task' &&
              !refreshed.isCompleted) {
            refreshed.complete();
          }
        }

        current.addListener(didRefresh);
        try {
          ads.setAppForeground(false);
          ads.setAppForeground(true);
          await refreshed.future.timeout(const Duration(seconds: 5));
        } finally {
          current.removeListener(didRefresh);
        }
      }

      fixture.status = [_status(type: 0, taskId: 'updated-task')];
      await resumeAndWaitForRefill();
      expect(fixture.statusRequests, [
        [_taskId],
      ]);
      expect(fixture.offerRequests, 2);

      fixture.status = [_status(type: 0, taskId: 'latest-task')];
      await resumeAndWaitForRefill();
      expect(fixture.statusRequests, [
        [_taskId],
        ['updated-task'],
      ]);
      expect(fixture.offerRequests, 3);

      fixture.status = [_status(type: 1, taskId: 'latest-task')];
      await ads.finishLanding(landing);
      expect(fixture.statusRequests, [
        [_taskId],
        ['updated-task'],
        ['latest-task'],
      ]);
      expect(fixture.offerRequests, 4);
      expect(fixture.rewardRequests.single.taskId, 'latest-task');
    },
  );

  test(
    'payout foreground updates only the clicked task and keeps the open batch',
    () async {
      final fixture = await _Fixture.create(
        placement: PSFortunePlacement.tasks,
      );
      final ads = fixture.ads;
      final firstOffer = ads.payoutOffers.value.single;
      final landing = ads.beginPayoutClick(firstOffer)!;
      ads.markLandingOpened(landing);
      fixture.status = [_status(type: 0, progress: 1)];
      ads.setAppForeground(false);
      ads.setAppForeground(true);
      await ads.finishLanding(landing, fromExternalReturn: true);
      expect(ads.payoutOffers.value.single.progress, 1);
      expect(ads.payoutOffers.value.single.target, 10);
      expect(fixture.statusRequests, [
        [_taskId],
      ]);
      expect(fixture.rewardRequests, isEmpty);
      expect(fixture.offerRequests, 1);

      final second = ads.beginPayoutClick(ads.payoutOffers.value.single)!;
      ads.markLandingOpened(second);
      fixture.status = [_status(type: 1, progress: 10)];
      await ads.finishLanding(second);
      expect(fixture.rewardRequests.single.taskId, _taskId);
      expect(fixture.offerRequests, 2);
      expect(ads.payoutOffers.value.single.taskId, 'replacement-task');
      expect(fixture.statusRequests, [
        [_taskId],
        [_taskId],
      ]);
    },
  );
}

const _bannerPlacement = PSFortunePlacement.wheelRewardBanner;
const _taskId = 'original-task';
const _creativeId = 'original-creative';

Map<String, Object> _status({
  required int type,
  String taskId = _taskId,
  String creativeId = _creativeId,
  int progress = 0,
}) => {
  'type': type,
  'music': taskId,
  'transiti': creativeId,
  'bread': progress,
  'rope': 10,
};

class _Fixture {
  _Fixture(this.placement);

  final PSFortunePlacement placement;
  final statusRequests = <List<String>>[];
  final offerPlacementRequests = <String?>[];
  final rewardRequests = <PSFortuneRewardRequest>[];
  List<Map<String, Object>> status = [_status(type: 0)];
  Future<List<Map<String, Object>>> Function()? nextStatusResponse;
  var offerRequests = 0;
  var failOfferRefill = false;
  var failTaskStatus = false;
  late final PSFortuneAds ads;

  static Future<_Fixture> create({
    PSFortunePlacement placement = _bannerPlacement,
    List<PSFortunePlacement> otherPlacements = const [],
    Future<bool> Function(PSFortuneRewardRequest)? onReward,
    bool memoryOnly = false,
    int payoutTaskCount = 1,
  }) async {
    const headers = FortuneAdsHeaders(
      packageName: 'test.app',
      userId: 'test-user',
      advertisingId: 'test-advertising-id',
      countryCode: 'US',
      networkType: 1,
    );
    final fixture = _Fixture(placement);
    final directory = memoryOnly
        ? null
        : await Directory.systemTemp.createTemp('fa-impression-');
    if (directory != null) {
      addTearDown(() => directory.delete(recursive: true));
    }
    fixture.ads = PSFortuneAds(
      createApi: (_) => FortuneAds(
        headers: () => headers,
        baseUrl: 'https://ads.example.test',
        adapter: _Adapter(fixture.respond),
      ),
      cacheDirectory: () async =>
          directory ?? (throw UnsupportedError('test has no disk cache')),
      mediaClient: MockClient(
        (_) async => http.Response.bytes(base64Decode(fortunePngBase64), 200),
      ),
      logger: _QuietLog(),
      onRewardCompleted: (reward) async {
        fixture.rewardRequests.add(reward);
        return onReward == null ? true : onReward(reward);
      },
    );
    addTearDown(fixture.ads.dispose);
    await fixture.ads.prefetch(
      headers: headers,
      isOrganicUser: true,
      isNewUser: false,
      payoutTaskCount: payoutTaskCount,
      placements: [placement, ...otherPlacements],
    );
    return fixture;
  }

  FutureOr<ResponseBody> respond(RequestOptions request) {
    if (request.path == '/api/charge') {
      final payload = request.data as Map<String, dynamic>;
      statusRequests.add(List<String>.from(payload['leg'] as List));
      if (failTaskStatus) return ResponseBody.fromString('', 503);
      final response = nextStatusResponse;
      if (response != null) {
        nextStatusResponse = null;
        return response().then((rows) => _json({'stay': 200, 'pizza': rows}));
      }
      return _json({'stay': 200, 'pizza': status});
    }
    final requestedPlacement = request.uri.queryParameters['worth'];
    offerPlacementRequests.add(requestedPlacement);
    if (requestedPlacement != placement.tag) {
      return _json({'stay': 200, 'pizza': []});
    }
    final first = ++offerRequests == 1;
    if (!first && failOfferRefill) return ResponseBody.fromString('', 503);
    final taskId = first ? _taskId : 'replacement-task';
    final offer = {
      'stuff': {
        'transiti': first ? _creativeId : 'replacement-creative',
        'music': taskId,
        'dirt': 'https://ads.example.test/$taskId',
        'animal': 'Example offer',
        if (placement.isIcon) 'peace': 1,
        'picture': {'while': 'https://ads.example.test/$taskId/image.png'},
        'bread': 0,
        'rope': 10,
      },
    };
    return _json({
      'stay': 200,
      'pizza': [
        offer,
        if (first &&
            placement == PSFortunePlacement.tasks &&
            request.uri.queryParameters['requirem'] == '2')
          {
            'stuff': {
              'music': 'second-task',
              'transiti': 'second-creative',
              'dirt': 'https://ads.example.test/second-task',
            },
          },
      ],
    });
  }
}

ResponseBody _json(Map<String, Object> data) => ResponseBody.fromString(
  jsonEncode(data),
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

class _QuietLog extends PSFortuneAdsLog {
  @override
  Future<void> write(Map<String, Object?> fields) async {}
}
