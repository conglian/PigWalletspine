import 'dart:async';

/// 一次曝光、点击或竞价回调。
class FortuneTrackingEvent {
  const FortuneTrackingEvent({
    required this.id,
    required this.placement,
    required this.name,
    required this.url,
    this.body,
    this.retryOnFailure = true,
  });

  final String id;
  final String placement;
  final String name;
  final Uri url;
  final Map<String, Object>? body;
  final bool retryOnFailure;
}

class _TrackingJob {
  _TrackingJob(this.event);

  final FortuneTrackingEvent event;
  final done = Completer<void>();
  Timer? timer;
  int attempts = 0;
  bool sending = false;
}

/// 按事件 ID 合并队列中的重复提交，每条事件同时最多发送一次。
/// 允许重试的事件默认每隔 5 秒重试，最多重试 10 次。
class FortuneTrackingQueue {
  FortuneTrackingQueue({
    required Future<bool> Function(FortuneTrackingEvent event, int attempt)
    send,
    void Function(FortuneTrackingEvent event, int attempts)? onDropped,
    Duration retryDelay = const Duration(seconds: 5),
    int maxRetries = 10,
  }) : _send = send,
       _onDropped = onDropped,
       _retryDelay = retryDelay,
       _maxRetries = maxRetries;

  final Future<bool> Function(FortuneTrackingEvent, int) _send;
  final void Function(FortuneTrackingEvent, int)? _onDropped;
  final Duration _retryDelay;
  final int _maxRetries;
  final _jobs = <String, _TrackingJob>{};
  bool _foreground = true;
  bool _disposed = false;

  /// 返回该事件离开队列的 Future，成功、耗尽重试和释放队列均会结束等待。
  Future<void> enqueue(FortuneTrackingEvent event) {
    if (_disposed) return Future<void>.value();
    final existing = _jobs[event.id];
    if (existing != null) return existing.done.future;
    final job = _jobs[event.id] = _TrackingJob(event);
    if (_foreground) unawaited(_attempt(job));
    return job.done.future;
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground || _disposed) return;
    _foreground = foreground;
    for (final job in _jobs.values.toList()) {
      if (!foreground) {
        // 后台取消待触发的定时器，前台恢复时沿用已消耗的次数。
        job.timer?.cancel();
        job.timer = null;
      } else if (job.attempts == 0) {
        unawaited(_attempt(job));
      } else {
        _schedule(job);
      }
    }
  }

  void _schedule(_TrackingJob job) {
    if (!_foreground || _disposed || job.sending || job.timer != null) return;
    job.timer = Timer(_retryDelay, () {
      job.timer = null;
      unawaited(_attempt(job));
    });
  }

  Future<void> _attempt(_TrackingJob job) async {
    if (!_foreground || _disposed || job.sending) return;
    job.sending = true;
    var success = false;
    try {
      success = await _send(job.event, ++job.attempts);
    } catch (_) {
      // 网络异常和发送回调返回 false 都计入同一重试预算。
    } finally {
      job.sending = false;
    }
    if (_disposed) return;
    final canRetry = job.event.retryOnFailure && _maxRetries > 0;
    if (success || !canRetry || job.attempts > _maxRetries) {
      _jobs.remove(job.event.id);
      job.done.complete();
      if (!success && canRetry) _onDropped?.call(job.event, job.attempts);
    } else {
      _schedule(job);
    }
  }

  void dispose() {
    _disposed = true;
    for (final job in _jobs.values) {
      job.timer?.cancel();
      job.done.complete();
    }
    _jobs.clear();
  }
}
