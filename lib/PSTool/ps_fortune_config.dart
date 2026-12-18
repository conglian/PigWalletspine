import 'dart:convert';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/services.dart';

import 'PSFortuneAds.dart';

class PSFortuneConfig {
  const PSFortuneConfig._(
    this.placements,
    this.taskNum,
    this.switches,
    this.faGroup,
    this.h5Open,
  );

  static const remoteKey = 'fa_config';
  static const _placementKeys = {
    'home_icon': PSFortunePlacement.homeIcon,
    'quiz_icon': PSFortunePlacement.quizIcon,
    'wheel_icon': PSFortunePlacement.wheelIcon,
    'cash_task': PSFortunePlacement.tasks,
    'quizpop_banner': PSFortunePlacement.quizRewardBanner,
    'wheelpop_banner': PSFortunePlacement.wheelRewardBanner,
  };

  final List<PSFortunePlacement> placements;
  final int taskNum;
  final Map<String, int> switches;
  final String faGroup;

  /// 0 在应用内打开，1 交给外部浏览器。
  final int h5Open;

  static PSFortuneConfig? fromRemote(RemoteConfigValue value) {
    if (value.source != ValueSource.valueRemote) return null;
    return _parse(value.asString());
  }

  static Future<PSFortuneConfig?> loadBundled() async {
    return _parse(await rootBundle.loadString('assets/File/$remoteKey.json'));
  }

  static PSFortuneConfig? _parse(String value) {
    final data = _decode(value);
    if (data == null) return null;
    final group = data['fa_group'];
    final h5Open = data['h5_open'];
    final switches = <String, int>{
      for (final key in _placementKeys.keys)
        if (data[key] case final int flag when flag == 0 || flag == 1)
          key: flag,
    };
    return PSFortuneConfig._(
      List.unmodifiable([
        for (final entry in _placementKeys.entries)
          if (switches[entry.key] == 1) entry.value,
      ]),
      _taskCount(data['task_num']) ?? 1,
      Map.unmodifiable(switches),
      group is String ? group.trim() : '',
      h5Open is int && h5Open == 1 ? 1 : 0,
    );
  }

  static Map<String, dynamic>? _decode(String value) {
    if (value.trim().isEmpty) return null;
    try {
      final json = jsonDecode(value);
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      return null;
    }
    return null;
  }

  static int? _taskCount(Object? value) =>
      value is int && value > 0 ? value : null;
}
