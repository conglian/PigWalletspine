import 'dart:convert';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggywalletspinearn/PSModel/PSAdModel.dart';
import 'package:piggywalletspinearn/PSTool/PSTBAEventTool.dart';
import 'package:piggywalletspinearn/PSTool/ps_ad_group_analytics.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_analytics.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const tbaInfo = MethodChannel('flutter_tba_info');
  const userProperties = MethodChannel(
    'com.piggywallet.spinfun.pro/user_properties',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final updates = <MethodCall>[];
  final requests = <http.Request>[];

  setUp(() {
    updates.clear();
    requests.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(
      tbaInfo,
      (call) async =>
          call.method == 'getDistinctId' ? 'test-user' : 'test-device',
    );
    messenger.setMockMethodCallHandler(userProperties, (call) async {
      updates.add(call);
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(tbaInfo, null);
      messenger.setMockMethodCallHandler(userProperties, null);
    });
  });

  Future<bool> report(PSAdModel model, {int idStatus = 200}) {
    return http.runWithClient(
      () => reportPSAdGroup(model),
      () => MockClient((request) async {
        requests.add(request);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final property = body['hermetic'] as Map<String, dynamic>;
        return http.Response(
          '',
          property.containsKey('group_id') ? idStatus : 200,
        );
      }),
    );
  }

  PSFortuneConfig faConfig(Map<String, Object?> data) =>
      PSFortuneConfig.fromRemote(
        RemoteConfigValue(
          utf8.encode(jsonEncode(data)),
          ValueSource.valueRemote,
        ),
      )!;

  test(
    'FA groups post in order even with all slots off and no ad changes',
    () async {
      final reporter = PSFortuneGroupReporter();
      final first = faConfig({'fa_group': ' A ', 'home_icon': 0});
      final next = faConfig({'fa_group': 'B', 'home_icon': 0});
      expect(first.placements, isEmpty);
      expect(next.placements, isEmpty);
      await http.runWithClient(
        () => Future.wait([
          reporter.report(first.faGroup),
          reporter.report(first.faGroup),
          reporter.report(next.faGroup),
          reporter.report(next.faGroup),
        ]),
        () => MockClient((request) async {
          requests.add(request);
          return http.Response('', 200);
        }),
      );
      expect(requests, hasLength(2));
      for (final (index, request) in requests.indexed) {
        expect(request.method, 'POST');
        expect(request.url, Uri.parse(PSRequestHelpers.tba_event_Url));
        final body = jsonDecode(request.body);
        expect(body['infima'], 'crewel');
        expect(body['hermetic'], {'fa_group': index == 0 ? 'A' : 'B'});
      }
      expect(updates, isEmpty);
    },
  );

  test(
    'optional FA group never disables tasks or sends an empty property',
    () async {
      final reporter = PSFortuneGroupReporter();
      await http.runWithClient(
        () async {
          for (final data in <Map<String, Object?>>[
            {},
            for (final value in [null, '', '   ', false, 1, [], {}])
              {'fa_group': value},
          ]) {
            final config = faConfig({...data, 'cash_task': 1, 'task_num': 3});
            expect(config.faGroup, isEmpty);
            expect(config.switches, {'cash_task': 1});
            expect(config.taskNum, 3);
            await reporter.report(config.faGroup);
          }
        },
        () => MockClient((request) async {
          requests.add(request);
          return http.Response('', 200);
        }),
      );
      expect(requests, isEmpty);
      expect(updates, isEmpty);
    },
  );

  test(
    'failed FA group can be reported again on the next config read',
    () async {
      final reporter = PSFortuneGroupReporter();
      await http.runWithClient(
        () async {
          await reporter.report('A');
          await reporter.report('A');
          await reporter.report('A');
        },
        () => MockClient((request) async {
          requests.add(request);
          return http.Response('', requests.length == 1 ? 503 : 200);
        }),
      );
      expect(requests, hasLength(2));
    },
  );

  test('posts each ad group property as a TBA user event', () async {
    final model = PSAdModel()
      ..groupName = 'test1'
      ..groupIds = ['A', 'B'];

    expect(await report(model), isTrue);

    expect(requests, hasLength(2));
    final properties = <String, Object?>{};
    for (final request in requests) {
      expect(request.method, 'POST');
      expect(request.url, Uri.parse(PSRequestHelpers.tba_event_Url));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(
        body.keys,
        unorderedEquals([
          'sheppard',
          'smutty',
          'chromium',
          'infima',
          'hermetic',
        ]),
      );
      expect(
        body,
        containsPair('sheppard', containsPair('walter', 'test-device')),
      );
      expect(body, containsPair('smutty', containsPair('barr', 'test-user')));
      expect(body, containsPair('chromium', containsPair('basso', isA<int>())));
      expect(body['infima'], 'crewel');
      final property =
          (body['hermetic'] as Map<String, dynamic>).entries.single;
      properties[property.key] = property.value;
    }
    expect(properties, {'group_name': 'test1', 'group_id': 'A,B'});
    expect(updates.single.method, 'setUserProperties');
    expect(updates.single.arguments, properties);
  });

  for (final status in [201, 503]) {
    test('reports failure when one group user event returns $status', () async {
      final model = PSAdModel()
        ..groupName = 'test1'
        ..groupIds = ['A'];

      expect(await report(model, idStatus: status), isFalse);
      expect(requests, hasLength(2));
      expect(updates.single.arguments, {
        'group_name': 'test1',
        'group_id': 'A',
      });
    });
  }

  test(
    'sends empty strings and clears Firebase properties for legacy groups',
    () async {
      expect(await report(PSAdModel()), isTrue);
      expect(
        requests.map((request) => jsonDecode(request.body)['hermetic']),
        unorderedEquals([
          {'group_name': ''},
          {'group_id': ''},
        ]),
      );
      expect(updates.single.arguments, {'group_name': null, 'group_id': null});
    },
  );
}
