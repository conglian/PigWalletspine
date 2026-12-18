import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/fortune_ads.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_ads_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('impression retries once on foreground with the original URL', () async {
    final directory = await Directory.systemTemp.createTemp('fortune-track-');
    addTearDown(() => directory.delete(recursive: true));
    final impression = Uri.parse('https://example.test/imp?payload=x%2By');
    final click = Uri.parse('https://example.test/click?payload=other');
    final requests = <Uri>[];
    final methods = <String>[];
    var impressionAttempts = 0;
    final media = MockClient.streaming((request, _) async {
      methods.add(request.method);
      requests.add(request.url);
      if (request.url == impression && ++impressionAttempts == 1) {
        throw http.ClientException('temporary');
      }
      return http.StreamedResponse(const Stream.empty(), 200);
    });
    final log = _TrackingLog();
    final ads = PSFortuneAds(
      mediaClient: media,
      cacheDirectory: () async => directory,
      logger: log,
    );
    addTearDown(ads.dispose);
    await _initialize(ads, _headers('first-account'));
    final offer = _offer(impression: impression, click: click);

    await Future.wait([ads.reportImpression(offer), ads.reportClick(offer)]);
    expect(requests, unorderedEquals([impression, click]));
    expect(await _retryFiles(directory), hasLength(1));

    ads.setAppForeground(false);
    expect(requests, unorderedEquals([impression, click]));
    ads.setAppForeground(true);
    await _waitFor(() async => impressionAttempts == 2);
    expect(await _retryFiles(directory), isEmpty);
    expect(requests, unorderedEquals([impression, click, impression]));
    expect(methods, everyElement('GET'));

    final reports = log.entries.where(
      (row) => row['event'] == 'request' && row['source'] == 'impression',
    );
    expect(reports.map((row) => row['attempt']), [1, 2]);
    expect(reports.map((row) => row['eventId']).toSet(), hasLength(1));
  });

  test(
    'a failed click survives startup for its account and is discarded after retry',
    () async {
      final directory = await Directory.systemTemp.createTemp('fortune-track-');
      addTearDown(() => directory.delete(recursive: true));
      final click = Uri.parse('https://example.test/click?data=a%2Bb');
      final requests = <Uri>[];
      final log = _TrackingLog();
      PSFortuneAds newAds() {
        final ads = PSFortuneAds(
          cacheDirectory: () async => directory,
          logger: log,
          mediaClient: MockClient.streaming((request, _) async {
            requests.add(request.url);
            return http.StreamedResponse(const Stream.empty(), 503);
          }),
        );
        addTearDown(ads.dispose);
        return ads;
      }

      final originalHeaders = _headers('first-account');
      final original = newAds();
      await _initialize(original, originalHeaders);
      await original.reportClick(_offer(click: click));
      expect(requests, [click]);
      expect(await _retryFiles(directory), hasLength(1));
      original.dispose();

      final other = newAds();
      await _initialize(other, _headers('other-account'));
      expect(requests, [click]);
      expect(await _retryFiles(directory), hasLength(1));
      other.dispose();

      final restarted = newAds();
      await _initialize(restarted, originalHeaders);
      await _waitFor(
        () async =>
            log.entries
                .where(
                  (row) => row['event'] == 'failed' && row['source'] == 'click',
                )
                .length >=
            2,
      );
      expect(requests, [click, click]);
      expect(await _retryFiles(directory), isEmpty);
      restarted.dispose();

      await _initialize(newAds(), originalHeaders);
      expect(requests, [click, click]);
      final reports = log.entries.where(
        (row) => row['event'] == 'request' && row['source'] == 'click',
      );
      expect(reports.map((row) => row['attempt']), [1, 2]);
      expect(reports.map((row) => row['eventId']).toSet(), hasLength(1));
    },
  );
}

FortuneAdsHeaders _headers(String userId) => FortuneAdsHeaders(
  packageName: 'example.test',
  userId: userId,
  advertisingId: 'test-ad-id',
  countryCode: 'US',
  networkType: 1,
);

Future<void> _initialize(PSFortuneAds ads, FortuneAdsHeaders headers) =>
    ads.prefetch(
      headers: headers,
      isOrganicUser: true,
      isNewUser: false,
      placements: const [],
    );

Future<List<File>> _retryFiles(Directory directory) => directory
    .list(recursive: true)
    .where(
      (entry) =>
          entry is File &&
          entry.uri.pathSegments.last == 'pending_retries.json',
    )
    .cast<File>()
    .toList();

Future<void> _waitFor(Future<bool> Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting for retry');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

PSFortuneCreative _offer({Uri? impression, Uri? click}) => PSFortuneCreative(
  placement: PSFortunePlacement.homeIcon,
  imageBytes: Uint8List(0),
  landingPage: Uri.parse('https://example.test/landing'),
  title: 'Offer',
  impressionUrl: impression,
  clickUrl: click,
);

class _TrackingLog extends PSFortuneAdsLog {
  final entries = <Map<String, Object?>>[];

  @override
  Future<void> write(Map<String, Object?> fields) async => entries.add(fields);
}
