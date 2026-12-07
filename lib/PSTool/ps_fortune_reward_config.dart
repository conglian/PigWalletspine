import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../PSModel/PSNumberModel.dart';

class PSFortuneRewardConfig {
  static final instance = PSFortuneRewardConfig();
  static const remoteKey = 'cash_fa_taskreward';
  static const _prizeKeys = ['money_prize', 'diamond_prize', 'gold_prize'];

  final _random = Random();
  Future<void>? _loading;
  List<List<MoneyPrize>> _bundled = const [];
  List<List<MoneyPrize>> _ranges = const [];
  int _taskNum = 1;

  int get taskNum => _taskNum;

  Future<void> ensureLoaded() => _loading ??= _loadBundled();

  Future<void> _loadBundled() async {
    final json = _decode(
      await rootBundle.loadString('assets/File/$remoteKey.json'),
    );
    _bundled = [
      for (var stage = 0; stage < _prizeKeys.length; stage++)
        _parseRanges(json[_prizeKeys[stage]], stage) ??
            (throw FormatException('Invalid bundled ${_prizeKeys[stage]}')),
    ];
    _ranges = _bundled;
    _taskNum = _taskCount(json['task_num']);
  }

  /// A remote document can override each stage independently of the local copy.
  /// Returns the configured integer task count before applying the fallback.
  Future<int?> applyRemote(String value) async {
    await ensureLoaded();
    Map<String, dynamic> json;
    try {
      json = value.trim().isEmpty ? const {} : _decode(value);
    } on FormatException {
      _ranges = _bundled;
      _taskNum = 1;
      rethrow;
    }
    _ranges = [
      for (var stage = 0; stage < _prizeKeys.length; stage++)
        _parseRanges(json[_prizeKeys[stage]], stage) ?? _bundled[stage],
    ];
    final taskNum = json['task_num'];
    _taskNum = _taskCount(taskNum);
    return taskNum is int ? taskNum : null;
  }

  /// Stages 0, 1 and 2 award cash, diamonds and gold respectively.
  double? rewardForStage(
    int stage, {
    required double balance,
    required double progress,
  }) {
    if (stage < 0 || stage >= _ranges.length) return null;
    final value = stage == 0 ? balance : progress;
    if (value.isNaN) return null;
    final ranges = _ranges[stage];
    final range =
        ranges
            .where(
              (range) => value >= range.firstNumber && value < range.endNumber,
            )
            .firstOrNull ??
        ranges.last;
    final min = range.prize.first;
    final max = range.prize.last;
    return double.parse(
      (min + _random.nextDouble() * (max - min)).toStringAsFixed(2),
    );
  }

  static Map<String, dynamic> _decode(String value) {
    final json = jsonDecode(value);
    if (json is Map<String, dynamic>) return json;
    throw const FormatException('Expected a Fortune reward config object');
  }

  static int _taskCount(Object? value) => value is int && value > 0 ? value : 1;

  static List<MoneyPrize>? _parseRanges(Object? value, int stage) {
    if (value is! List || value.isEmpty) return null;
    final ranges = <MoneyPrize>[];
    try {
      for (final row in value) {
        if (row is! Map<String, dynamic>) return null;
        final range = MoneyPrize.fromJson(row);
        if (range.type != stage ||
            range.firstNumber < 0 ||
            range.endNumber <= range.firstNumber ||
            range.prize.length != 2 ||
            range.prize.any((amount) => !amount.isFinite || amount <= 0) ||
            range.prize.first > range.prize.last) {
          return null;
        }
        ranges.add(range);
      }
    } catch (_) {
      return null;
    }
    return ranges;
  }
}
