import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/PSToponChannel.dart';
import 'package:piggywalletspinearn/PSTool/ps_ad_remote_config.dart';

String legacyConfig(String unitId) => jsonEncode({
  'jcyduijc': 100,
  'ewmgvdvf': 100,
  'nskdh_switch': false,
  'nskdh_int': [
    {
      'twbvgilf': unitId,
      'gjqlbdeg': 'cloudx',
      'ntuoinuo': 'interstitial',
      'mtnbnrsg': 3000,
    },
  ],
  'nskdh_rv': [],
});

void main() {
  const defaultKey = PSAdRemoteConfig.defaultKey;
  const channelKeys = {
    PSToponChannel.mintegral: 'nskdh_ad_mtg',
    PSToponChannel.facebook: 'nskdh_ad_fb',
    PSToponChannel.tiktok: 'nskdh_ad_tt',
    PSToponChannel.unity: 'nskdh_ad_unity',
    PSToponChannel.moloco: 'nskdh_ad_moloco',
  };
  for (final entry in channelKeys.entries) {
    test('uses ${entry.value} for ${entry.key.name}', () {
      final requested = <String>[];
      final result = PSAdRemoteConfig.select(
        channel: entry.key,
        read: (key) {
          requested.add(key);
          return legacyConfig(key);
        },
      );

      expect(requested, [entry.value]);
      expect(result?.key, entry.value);
      expect(result?.model.nskdh_int.single.twbvgilf, entry.value);
    });
  }

  for (final channel in [PSToponChannel.organic, PSToponChannel.other]) {
    test('uses the default parameter for ${channel.name}', () {
      final requested = <String>[];
      final result = PSAdRemoteConfig.select(
        channel: channel,
        read: (key) {
          requested.add(key);
          return legacyConfig(key);
        },
      );

      expect(requested, [defaultKey]);
      expect(result?.key, defaultKey);
    });
  }

  test('falls back for blank, malformed, or incomplete channel JSON', () {
    for (final invalid in [' ', '{bad', '[]', '{"nskdh_switch":true}']) {
      final result = PSAdRemoteConfig.select(
        channel: PSToponChannel.facebook,
        read: (key) => key == defaultKey ? legacyConfig('default') : invalid,
      );

      expect(result?.key, defaultKey, reason: invalid);
      expect(result?.model.nskdh_int.single.twbvgilf, 'default');
    }
  });

  test('accepts the readable ad JSON with group metadata', () {
    final result = PSAdRemoteConfig.select(
      channel: PSToponChannel.unity,
      read: (_) => jsonEncode({
        'group_name': 'test1',
        'group_id': ['A'],
        'iv': [
          {
            'unitId': 'unity-interstitial',
            'platform': 'topon',
            'adtype': 'interstitial',
            'ctime': 3000,
            'weight': 3,
          },
        ],
        'rv': [
          {
            'unitId': 'unity-reward',
            'platform': 'cloudx',
            'adtype': 'reward',
            'ctime': 3000,
            'weight': 3,
          },
        ],
      }),
    );
    expect(result?.key, 'nskdh_ad_unity');
    expect(result?.model.nskdh_int.single.twbvgilf, 'unity-interstitial');
    expect(result?.model.nskdh_int.single.ntuoinuo, 'interstitial');
    expect(result?.model.nskdh_int.single.mtnbnrsg, 3000);
    expect(result?.model.nskdh_rv.single.twbvgilf, 'unity-reward');
    expect(result?.model.nskdh_rv.single.gjqlbdeg, 'cloudx');
    expect(result?.model.nskdh_rv.single.ntuoinuo, 'reward');
    expect(result?.model.groupName, 'test1');
    expect(result?.model.groupIds, ['A']);
  });

  test(
    'uses the default config for a readable JSON with a malformed ad unit',
    () {
      final result = PSAdRemoteConfig.select(
        channel: PSToponChannel.tiktok,
        read: (key) => key == defaultKey
            ? legacyConfig('default')
            : jsonEncode({
                'iv': [
                  {
                    'unitId': '',
                    'platform': 'topon',
                    'adtype': 'interstitial',
                    'ctime': 3000,
                  },
                ],
                'rv': [],
              }),
      );
      expect(result?.key, defaultKey);
    },
  );

  test(
    'allows bundled fallback when Firebase has no valid ad configuration',
    () {
      final result = PSAdRemoteConfig.select(
        channel: PSToponChannel.moloco,
        read: (key) => key == defaultKey ? '{}' : '',
      );
      expect(result, isNull);
    },
  );
}
