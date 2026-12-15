import 'dart:convert';

import 'package:flutter/services.dart';

import 'PSFortuneAds.dart';

class PSFortuneConfig {
  const PSFortuneConfig._(this.placements, this.taskNum);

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

  static Future<PSFortuneConfig> load({String? remoteValue}) async {
    final bundled = _decode(
      await rootBundle.loadString('assets/File/$remoteKey.json'),
    );
    final remote = _decode(remoteValue);
    return PSFortuneConfig._(
      List.unmodifiable([
        for (final entry in _placementKeys.entries)
          if (_enabled(remote[entry.key]) ??
              _enabled(bundled[entry.key]) ??
              false)
            entry.value,
      ]),
      _taskCount(remote['task_num']) ?? _taskCount(bundled['task_num']) ?? 1,
    );
  }

  static Map<String, dynamic> _decode(String? value) {
    if (value == null || value.trim().isEmpty) return const {};
    try {
      final json = jsonDecode(value);
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      return const {};
    }
    return const {};
  }

  static bool? _enabled(Object? value) {
    if (value is! int || (value != 0 && value != 1)) return null;
    return value == 1;
  }

  static int? _taskCount(Object? value) =>
      value is int && value > 0 ? value : null;
}
