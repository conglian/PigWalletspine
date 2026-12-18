import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:piggywalletspinearn/PSTool/PSFortuneAds.dart';
import 'package:piggywalletspinearn/PSTool/PSTBAEventTool.dart';
import 'package:piggywalletspinearn/PSTool/ps_analytics_outbox.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only a failed generic analytics post is stored', () async {
    final directory = await Directory.systemTemp.createTemp('analytics-post-');
    addTearDown(() => directory.delete(recursive: true));
    final previousProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _PathProvider(directory.path);
    addTearDown(() => PathProviderPlatform.instance = previousProvider);
    final endpoints = <Uri>[];
    final statusCodes = [200, 201, 503, 503, 503, 503];
    final helper = PSRequestHelpers();
    final folder = Directory('${directory.path}/ps_event_outbox');

    await http.runWithClient(
      () async {
        expect(await helper.post({'infima': 'ok'}, 0), '');
        expect(await helper.post({'infima': 'created'}, 0), 'receipt');
        expect(await folder.exists(), isFalse);
        expect(await helper.post({'infima': 'fa_impression'}, 0), isNull);
        expect(await helper.post({'infima': 'fa_click'}, 0), isNull);
        expect(await folder.exists(), isFalse);
        expect(await helper.post({'infima': 'remember-me'}, 0), isNull);
        expect(await helper.post({'infima': 'install'}, 1), isNull);
      },
      () => MockClient((request) async {
        final status = statusCodes[endpoints.length];
        endpoints.add(request.url);
        return http.Response(status == 200 ? '' : 'receipt', status);
      }),
    );

    expect(
      endpoints,
      List.filled(6, Uri.parse(PSRequestHelpers.tba_event_Url)),
    );
    final files = await folder.list().toList();
    expect(files, hasLength(1));
    expect(
      await (files.single as File).readAsString(),
      contains('remember-me'),
    );
  });

  test('a stalled generic analytics request is aborted and stored', () async {
    final directory = await Directory.systemTemp.createTemp(
      'analytics-timeout-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final previousProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _PathProvider(directory.path);
    addTearDown(() => PathProviderPlatform.instance = previousProvider);
    final client = _StalledClient();
    final deadline = Completer<_ManualTimer>();
    final sent = runZoned(
      () => http.runWithClient(
        () => PSRequestHelpers().post({'infima': 'timed-out'}, 0),
        () => client,
      ),
      zoneSpecification: ZoneSpecification(
        createTimer: (_, parent, zone, duration, callback) {
          if (duration == const Duration(seconds: 15)) {
            final timer = _ManualTimer((_) => callback(), periodic: false);
            deadline.complete(timer);
            return timer;
          }
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    (await deadline.future.timeout(const Duration(seconds: 5))).fire();
    expect(await sent, isNull);
    expect(client.aborted, isTrue);
    expect(client.closed, isTrue);
    final files = await Directory(
      '${directory.path}/ps_event_outbox',
    ).list().toList();
    expect(files, hasLength(1));
    expect(await (files.single as File).readAsString(), contains('timed-out'));
  });

  for (final (placement, task, page) in [
    (PSFortunePlacement.homeIcon, 'home_icon', 'home'),
    (PSFortunePlacement.quizIcon, 'quiz_icon', 'quiz'),
    (PSFortunePlacement.wheelIcon, 'wheel_icon', 'wheel'),
    (PSFortunePlacement.tasks, 'cash_task', 'cash'),
    (PSFortunePlacement.quizRewardBanner, 'quizpop_banner', 'pop'),
    (PSFortunePlacement.wheelRewardBanner, 'wheelpop_banner', 'pop'),
  ]) {
    test(
      'TBA uses the expected endpoint and event properties for $task',
      () async {
        const channel = MethodChannel('flutter_tba_info');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => 'test');
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final previousSink = psFortuneAnalyticsSink;
        addTearDown(() {
          psFortuneAnalyticsSink = previousSink;
          PSFortuneAds.instance.setEventReporter(null);
        });
        final endpoint = Uri.parse(PSRequestHelpers.tba_event_Url_debug);
        expect(Uri.parse(PSRequestHelpers.tba_event_Url), endpoint);
        const events = [
          'fa_request',
          'fa_return',
          'fa_return_fail',
          'fa_chance',
          'fa_impression',
          'fa_click',
          'fa_task_complete',
          'fa_revenue',
        ];
        final sent = Completer<void>();
        final requests = <(String, Uri)>[];
        final properties = <String, Map<String, dynamic>>{};
        await http.runWithClient(
          () async {
            startPSFortuneAnalytics();
            for (final event in events) {
              reportPSFortuneEvent(
                event,
                placement,
                revenue: event == 'fa_revenue' ? 0.5 : null,
              );
            }
            await sent.future.timeout(const Duration(seconds: 5));
          },
          () => MockClient((request) async {
            final event = jsonDecode(request.body) as Map<String, dynamic>;
            final name = event['infima'] as String;
            requests.add((name, request.url));
            properties[name] = event['hermetic'] as Map<String, dynamic>;
            if (requests.length == events.length) sent.complete();
            return http.Response('ok', 200);
          }),
        );
        expect(
          requests,
          unorderedEquals([for (final event in events) (event, endpoint)]),
        );
        final taskFields = {'task_nun_string': task};
        final pageFields = {...taskFields, 'page': page};
        expect(properties, {
          'fa_request': taskFields,
          'fa_return': taskFields,
          'fa_return_fail': <String, dynamic>{},
          'fa_chance': <String, dynamic>{},
          'fa_impression': pageFields,
          'fa_click': pageFields,
          'fa_task_complete': pageFields,
          'fa_revenue': {...taskFields, 'revenue': 0.5},
        });
      },
    );
  }

  test(
    'TBA upgrades both old H5 show names and preserves page events',
    () async {
      final sent = <dynamic>[];
      await http.runWithClient(
        () async {
          for (final name in [' h5_show', 'h5_show', 'hweb_show', 'h5_page']) {
            await PSRequestHelpers().post({'infima': name, 'hermetic': {}}, 0);
          }
        },
        () => MockClient((request) async {
          sent.add(jsonDecode(request.body)['infima']);
          return http.Response('ok', 200);
        }),
      );
      expect(sent, ['hweb_show', 'hweb_show', 'hweb_show', 'h5_page']);
    },
  );

  test('TBA upgrades legacy task fields only in event properties', () async {
    final sent = <dynamic>[];
    await http.runWithClient(
      () async {
        for (final fields in [
          {'task_num': 'quiz_icon'},
          {'task_num': 3, 'page': 'pop'},
          {'task_num': 4, 'task_nun_string': 'home_icon'},
        ]) {
          await PSRequestHelpers().post({
            'infima': 'fa_task_complete',
            'hermetic': fields,
          }, 0);
        }
      },
      () => MockClient((request) async {
        sent.add(jsonDecode(request.body)['hermetic']);
        return http.Response('ok', 200);
      }),
    );
    expect(sent, [
      {'task_nun_string': 'quiz_icon'},
      {'task_nun_string': '3', 'page': 'pop'},
      {'task_nun_string': 'home_icon'},
    ]);
  });

  test(
    'startup and 30-second scans replay only pending request snapshots',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'analytics-replay-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final storageErrors = <Object>[];
      final firstEndpoint = Uri.parse('https://first.example.test/analytics');
      final secondEndpoint = Uri.parse('https://second.example.test/analytics');
      final firstHeaders = {'X-Config': 'original-one'};
      const secondHeaders = {'X-Config': 'original-two'};
      final outbox = PSAnalyticsOutbox(
        directory: () async => directory,
        send: (_, _, _) async => null,
        onStorageError: storageErrors.add,
      );
      final firstFailure = outbox.send(firstEndpoint, firstHeaders, 'one');
      firstHeaders['X-Config'] = 'changed-after-send';
      await Future.wait([
        firstFailure,
        outbox.send(secondEndpoint, secondHeaders, 'two'),
      ]);

      final calls = <(Uri, String?, String)>[];
      final firstRetryStarted = Completer<void>();
      final firstRetry = Completer<String?>();
      var acceptSecond = false;
      final restarted = PSAnalyticsOutbox(
        directory: () async => directory,
        send: (endpoint, headers, body) async {
          calls.add((endpoint, headers['X-Config'], body));
          if (body == 'one') {
            firstRetryStarted.complete();
            return firstRetry.future;
          }
          return acceptSecond ? 'ok' : null;
        },
        onStorageError: storageErrors.add,
      );
      addTearDown(restarted.stop);
      final timers = <_ManualTimer>[];
      final intervals = <Duration>[];
      runZoned(
        () {
          restarted.start();
          restarted.start();
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (_, _, _, duration, callback) {
            intervals.add(duration);
            final timer = _ManualTimer(callback);
            timers.add(timer);
            return timer;
          },
        ),
      );
      expect(intervals, [const Duration(seconds: 30)]);

      // Nothing ticks the timer yet. The first replay is the startup scan.
      await firstRetryStarted.future.timeout(const Duration(seconds: 5));
      final startup = restarted.retryPending();
      timers.single.fire();
      expect(restarted.retryPending(), same(startup));
      firstRetry.complete('ok');
      await startup;
      expect(
        calls,
        unorderedEquals([
          (firstEndpoint, 'original-one', 'one'),
          (secondEndpoint, 'original-two', 'two'),
        ]),
      );

      acceptSecond = true;
      timers.single.fire();
      await restarted.retryPending();
      expect(calls.length, 3);
      expect(calls.last, (secondEndpoint, 'original-two', 'two'));

      timers.single.fire();
      await restarted.retryPending();
      expect(calls.length, 3);
      expect(storageErrors, isEmpty);
    },
  );

  test('outbox skips queued requests that are no longer eligible', () async {
    final directory = await Directory.systemTemp.createTemp(
      'analytics-replay-policy-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final endpoint = Uri.parse('https://first.example.test/analytics');
    final storageErrors = <Object>[];
    final outbox = PSAnalyticsOutbox(
      directory: () async => directory,
      send: (_, _, _) async => null,
      onStorageError: storageErrors.add,
    );
    await outbox.send(endpoint, const {}, 'excluded-event');
    await outbox.send(endpoint, const {}, 'still-eligible');

    final delivered = <String>[];
    final reopened = PSAnalyticsOutbox(
      directory: () async => directory,
      send: (_, _, body) async {
        delivered.add(body);
        return 'ok';
      },
      shouldRetry: (body) => body == 'still-eligible',
      onStorageError: storageErrors.add,
    );
    await reopened.retryPending();
    expect(delivered, ['still-eligible']);
    expect(
      await Directory('${directory.path}/ps_event_outbox').list().toList(),
      isEmpty,
    );
    expect(storageErrors, isEmpty);
  });
}

class _PathProvider extends PathProviderPlatform {
  _PathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _StalledClient extends http.BaseClient {
  bool aborted = false;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await (request as http.AbortableRequest).abortTrigger;
    aborted = true;
    throw http.RequestAbortedException(request.url);
  }

  @override
  void close() => closed = true;
}

class _ManualTimer implements Timer {
  _ManualTimer(this.callback, {this.periodic = true});

  final void Function(Timer) callback;
  final bool periodic;

  @override
  bool isActive = true;

  @override
  int tick = 0;

  @override
  void cancel() => isActive = false;

  void fire() {
    if (!isActive) return;
    tick++;
    if (!periodic) isActive = false;
    callback(this);
  }
}
