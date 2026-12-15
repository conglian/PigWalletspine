import 'dart:convert';

import '../PSModel/PSAdModel.dart';
import 'PSToponChannel.dart';

class PSAdRemoteConfig {
  const PSAdRemoteConfig._(this.key, this.json, this.model);

  static const defaultKey = 'nskdh_ad_config';
  static const _channelKeys = {
    PSToponChannel.mintegral: 'nskdh_ad_mtg',
    PSToponChannel.facebook: 'nskdh_ad_fb',
    PSToponChannel.tiktok: 'nskdh_ad_tt',
    PSToponChannel.unity: 'nskdh_ad_unity',
    PSToponChannel.moloco: 'nskdh_ad_moloco',
  };

  final String key;
  final String json;
  final PSAdModel model;

  static PSAdRemoteConfig? select({
    required PSToponChannel channel,
    required String Function(String key) read,
  }) {
    final channelKey = _channelKeys[channel];
    for (final key in [?channelKey, defaultKey]) {
      final raw = read(key).trim();
      if (raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) continue;
        final config = _normalize(decoded);
        return PSAdRemoteConfig._(
          key,
          jsonEncode(config),
          PSAdModel.fromJson(config),
        );
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return null;
  }

  static Map<String, dynamic> _normalize(Map<String, dynamic> config) {
    if (!config.containsKey('iv') && !config.containsKey('rv')) return config;
    return {
      ...config,
      'jcyduijc': config['jcyduijc'] ?? 0,
      'ewmgvdvf': config['ewmgvdvf'] ?? 0,
      'nskdh_switch': config['nskdh_switch'] ?? false,
      'nskdh_int':
          config['nskdh_int'] ?? _placements(config['iv'], 'interstitial'),
      'nskdh_rv': config['nskdh_rv'] ?? _placements(config['rv'], 'reward'),
    };
  }

  static List<Map<String, dynamic>> _placements(Object? value, String type) {
    if (value is! List) throw const FormatException('Invalid ad placements');
    return value.map((entry) {
      if (entry is! Map<String, dynamic> || entry['adtype'] != type) {
        throw const FormatException('Invalid ad placement type');
      }
      final id = entry['unitId'];
      final platform = entry['platform'];
      if (id is! String ||
          id.trim().isEmpty ||
          (platform != 'topon' && platform != 'cloudx')) {
        throw const FormatException('Invalid ad placement');
      }
      return {
        'twbvgilf': id,
        'gjqlbdeg': platform,
        'ntuoinuo': type,
        'mtnbnrsg': entry['ctime'],
        'ecpm': entry['ecpm'],
      };
    }).toList();
  }
}
