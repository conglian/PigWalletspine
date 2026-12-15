import 'package:adjust_sdk/adjust.dart';
import 'package:adjust_sdk/adjust_event.dart';

class PSAdjustGameplay {
  static final instance = PSAdjustGameplay();

  static const _correctAnswerToken = '57jq4u';
  static const _stayTimeToken = 'wh6go8';

  final _pending = <AdjustEvent>[];
  bool _ready = false;
  int? _stayTime;

  void sdkReady() {
    _ready = true;
    final seconds = _stayTime;
    if (seconds != null) {
      Adjust.addGlobalCallbackParameter('stay_time', '$seconds');
    }
    for (final event in _pending) {
      Adjust.trackEvent(event);
    }
    _pending.clear();
  }

  void reportCorrectAnswer(int count) {
    _track(
      AdjustEvent(_correctAnswerToken)
        ..addCallbackParameter('answer_true_c', '$count'),
    );
  }

  void setStayTime(int seconds) {
    if (_stayTime == seconds) return;
    _stayTime = seconds;
    if (_ready) Adjust.addGlobalCallbackParameter('stay_time', '$seconds');
  }

  void reportStayTime(String day, int seconds) {
    setStayTime(seconds);
    _track(
      AdjustEvent(_stayTimeToken)
        ..addCallbackParameter('stay_time', '$seconds')
        ..addCallbackParameter('stay_date', day),
    );
  }

  void _track(AdjustEvent event) {
    if (_ready) {
      Adjust.trackEvent(event);
    } else {
      _pending.add(event);
    }
  }
}
