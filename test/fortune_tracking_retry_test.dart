import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_ads_log.dart';

void main() {
  testWidgets('partner tracking preserves its URL and sends one attempt', (
    tester,
  ) async {
    final impression = Uri.parse('https://example.test/imp?payload=x%2By');
    final click = Uri.parse('https://example.test/click?payload=other');
    final requests = <Uri>[];
    final methods = <String>[];
    final media = MockClient.streaming((request, _) async {
      methods.add(request.method);
      requests.add(request.url);
      if (request.url == impression) {
        throw http.ClientException('temporary');
      }
      return http.StreamedResponse(const Stream.empty(), 200);
    });
    final log = _TrackingLog();
    final ads = PSFortuneAds(mediaClient: media, logger: log);
    addTearDown(ads.dispose);
    final offer = _offer(impression: impression, click: click);

    final impressionDone = ads.reportImpression(offer);
    final clickDone = ads.reportClick(offer);
    await tester.pump(Duration.zero);
    expect(requests, unorderedEquals([impression, click]));
    await impressionDone;
    await clickDone;
    await tester.pump(const Duration(minutes: 1));
    expect(requests, unorderedEquals([impression, click]));
    expect(methods, everyElement('GET'));

    final reports = log.entries.where((row) => row['event'] == 'request');
    expect(reports.map((row) => row['attempt']), [1, 1]);
    expect(reports.map((row) => row['eventId']).toSet(), hasLength(2));
  });

  testWidgets('a failed click is only sent again for a new click', (
    tester,
  ) async {
    final click = Uri.parse('https://example.test/click');
    final requests = <Uri>[];
    final media = MockClient.streaming((request, _) async {
      requests.add(request.url);
      return http.StreamedResponse(const Stream.empty(), 503);
    });
    final log = _TrackingLog();
    final ads = PSFortuneAds(mediaClient: media, logger: log);
    addTearDown(ads.dispose);

    final done = ads.reportClick(_offer(click: click));
    await tester.pump(Duration.zero);
    await done;
    expect(requests, [click]);
    ads.setAppForeground(false);
    await tester.pump(const Duration(minutes: 1));
    ads.setAppForeground(true);
    await tester.pump(const Duration(minutes: 1));
    expect(requests, [click]);

    final nextClick = ads.reportClick(_offer(click: click));
    await tester.pump(Duration.zero);
    await nextClick;
    await tester.pump(const Duration(minutes: 1));
    expect(requests, [click, click]);
    expect(
      log.entries.where((row) => row['event'] == 'retry_exhausted'),
      isEmpty,
    );
  });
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
