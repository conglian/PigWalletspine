import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PSDailyStayTime {
  PSDailyStayTime({
    required SharedPreferences preferences,
    required void Function(String day, int seconds) onUpload,
    required ValueChanged<int> onDayRestored,
    DateTime Function()? now,
    Stopwatch? stopwatch,
  }) : _preferences = preferences,
       _onUpload = onUpload,
       _onDayRestored = onDayRestored,
       _now = now ?? DateTime.now,
       _stopwatch = (stopwatch ?? Stopwatch())..start();

  static const _storageKey = 'ps_stay_time_daily';
  static const _interval = 2 * Duration.microsecondsPerMinute;

  final SharedPreferences _preferences;
  final void Function(String day, int seconds) _onUpload;
  final ValueChanged<int> _onDayRestored;
  final DateTime Function() _now;
  final Stopwatch _stopwatch;
  Future<void> _saving = Future.value();
  Timer? _timer;
  DateTime? _lastWallTime;
  int _lastElapsed = 0;
  String? _day;
  int _total = 0;
  int _lastReportedSeconds = -1;

  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_lastWallTime != null) return;
      final now = _now();
      _startDayIfNeeded(now);
      _lastWallTime = now;
      _lastElapsed = _stopwatch.elapsedMicroseconds;
      _schedule(now);
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_lastWallTime == null) return;
      _timer?.cancel();
      _sample(_now());
      _lastWallTime = null;
      _reportIfAdvanced(_total ~/ Duration.microsecondsPerSecond);
      _save();
    }
  }

  void dispose() {
    _timer?.cancel();
    _stopwatch.stop();
  }

  DateTime _startOfDay(DateTime time) =>
      DateTime(time.year, time.month, time.day);

  DateTime _nextMidnight(DateTime time) =>
      DateTime(time.year, time.month, time.day + 1);

  void _startDayIfNeeded(DateTime now) {
    final day = _startOfDay(now).toIso8601String().split('T').first;
    if (day == _day) return;
    final saved = _preferences.getString(_storageKey)?.split(':');
    _total = 0;
    _lastReportedSeconds = -1;
    if (saved != null && saved.first == day && saved.length >= 2) {
      _total = max(0, int.tryParse(saved[1]) ?? 0);
      final seconds = _total ~/ Duration.microsecondsPerSecond;
      // Older snapshots saved positive elapsed time at upload points.
      if (saved.length == 2 && _total > 0) {
        _lastReportedSeconds = seconds;
      } else if (saved.length == 3) {
        _lastReportedSeconds = (int.tryParse(saved[2]) ?? -1).clamp(
          -1,
          seconds,
        );
      }
    }
    _day = day;
    _save();
    _onDayRestored(_total ~/ Duration.microsecondsPerSecond);
  }

  void _sample(DateTime now) {
    final previous = _lastWallTime!;
    final elapsed = _stopwatch.elapsedMicroseconds;
    final delta = elapsed - _lastElapsed;
    _lastWallTime = now;
    _lastElapsed = elapsed;
    if (_startOfDay(now) == _startOfDay(previous)) {
      _add(delta);
      return;
    }

    // Foreground elapsed time is monotonic. Local midnight divides the totals.
    final today = min(delta, now.difference(_startOfDay(now)).inMicroseconds);
    final yesterday = min(
      delta - today,
      _nextMidnight(previous).difference(previous).inMicroseconds,
    );
    _add(yesterday);
    _startDayIfNeeded(now);
    _add(today);
  }

  void _add(int elapsed) {
    final previousBucket = _total ~/ _interval;
    _total += elapsed;
    final bucket = _total ~/ _interval;
    if (previousBucket == bucket) return;
    for (var i = previousBucket + 1; i <= bucket; i++) {
      _reportIfAdvanced(i * _interval ~/ Duration.microsecondsPerSecond);
    }
    _save();
  }

  void _reportIfAdvanced(int seconds) {
    if (seconds <= _lastReportedSeconds) return;
    _lastReportedSeconds = seconds;
    _onUpload(_day!, seconds);
  }

  void _schedule(DateTime now) {
    final untilCheckpoint = _interval - (_total % _interval);
    final untilMidnight = _nextMidnight(now).difference(now).inMicroseconds;
    _timer = Timer(
      Duration(microseconds: min(untilCheckpoint, untilMidnight)),
      () {
        final now = _now();
        _sample(now);
        _schedule(now);
      },
    );
  }

  void _save() {
    final snapshot = '$_day:$_total:$_lastReportedSeconds';
    _saving = _saving
        .then((_) async {
          await _preferences.setString(_storageKey, snapshot);
        })
        .catchError((Object error) {
          debugPrint(
            'Could not save foreground stay time: ${error.runtimeType}',
          );
        });
  }
}
