import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_daily_stay_time.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('reports cumulative two-minute checkpoints across active sessions', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime(2026, 12, 15, 10));
      final uploads = <(String, int)>[];
      final tracker = PSDailyStayTime(
        preferences: prefs,
        now: clock.now,
        stopwatch: clock.stopwatch(),
        onDayRestored: (_) {},
        onUpload: (day, seconds) => uploads.add((day, seconds)),
      );
      tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
      async.elapse(const Duration(seconds: 90));
      tracker.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(uploads, isEmpty);
      tracker.didChangeAppLifecycleState(AppLifecycleState.hidden);
      tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(uploads, [('2026-12-15', 90)]);
      async.elapse(const Duration(minutes: 5));

      tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
      async.elapse(const Duration(seconds: 29));
      expect(uploads, hasLength(1));
      async.elapse(const Duration(seconds: 1));
      async.elapse(const Duration(minutes: 2, seconds: 1));
      tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(uploads, [
        ('2026-12-15', 90),
        ('2026-12-15', 120),
        ('2026-12-15', 240),
        ('2026-12-15', 241),
      ]);
      tracker.dispose();
    });
  });

  test(
    'quick foreground returns report 841 only once and retain fractions',
    () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime(2026, 12, 16, 10));
        final uploads = <int>[];
        final tracker = PSDailyStayTime(
          preferences: prefs,
          now: clock.now,
          stopwatch: clock.stopwatch(),
          onDayRestored: (_) {},
          onUpload: (_, seconds) => uploads.add(seconds),
        );
        tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.elapse(const Duration(seconds: 841, milliseconds: 200));
        tracker.didChangeAppLifecycleState(AppLifecycleState.hidden);
        for (var i = 0; i < 2; i++) {
          tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
          async.elapse(const Duration(milliseconds: 400));
          tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
        }
        expect(uploads.where((seconds) => seconds >= 840), [840, 841, 842]);
        tracker.dispose();
      });
    },
  );

  test(
    'restores reported seconds across upgrades and same-day restarts',
    () async {
      await prefs.setString('ps_stay_time_daily', '2026-12-16:841200000');
      fakeAsync((async) {
        final clock = async.getClock(DateTime(2026, 12, 16, 10));
        final uploads = <int>[];
        for (final milliseconds in [200, 650, 100]) {
          final tracker = PSDailyStayTime(
            preferences: prefs,
            now: clock.now,
            stopwatch: clock.stopwatch(),
            onDayRestored: (_) {},
            onUpload: (_, seconds) => uploads.add(seconds),
          );
          tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
          async.elapse(Duration(milliseconds: milliseconds));
          tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
          tracker.dispose();
          async.flushMicrotasks();
        }
        expect(uploads, [842]);
      });
    },
  );

  test('midnight resets the day while the app remains in foreground', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime(2026, 12, 15, 23, 57, 30));
      final restored = <int>[];
      final uploads = <(String, int)>[];
      final tracker = PSDailyStayTime(
        preferences: prefs,
        now: clock.now,
        stopwatch: clock.stopwatch(),
        onDayRestored: restored.add,
        onUpload: (day, seconds) => uploads.add((day, seconds)),
      );
      tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
      async.elapse(const Duration(minutes: 2, seconds: 30));
      expect(uploads, [('2026-12-15', 120)]);
      expect(restored, [0, 0]);
      async.elapse(const Duration(seconds: 119));
      expect(uploads, hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(uploads.last, ('2026-12-16', 120));
      tracker.dispose();
    });
  });

  test('cold launch restores only the saved time for the current day', () {
    fakeAsync((async) {
      final clock = async.getClock(DateTime(2026, 12, 15, 22));
      final restored = <int>[];
      final uploads = <(String, int)>[];
      PSDailyStayTime open() {
        return PSDailyStayTime(
          preferences: prefs,
          now: clock.now,
          stopwatch: clock.stopwatch(),
          onDayRestored: restored.add,
          onUpload: (day, seconds) => uploads.add((day, seconds)),
        )..didChangeAppLifecycleState(AppLifecycleState.resumed);
      }

      final first = open();
      async.elapse(const Duration(seconds: 119, milliseconds: 750));
      first.didChangeAppLifecycleState(AppLifecycleState.paused);
      first.dispose();
      async.flushMicrotasks();

      final second = open();
      async.elapse(const Duration(milliseconds: 250));
      expect(uploads, [('2026-12-15', 119), ('2026-12-15', 120)]);
      second.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(uploads, [('2026-12-15', 119), ('2026-12-15', 120)]);
      second.dispose();
      async.elapse(const Duration(hours: 3));

      final third = open();
      expect(restored, [0, 119, 0]);
      third.dispose();
    });
  });
}
