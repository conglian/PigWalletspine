import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

typedef PSAnalyticsSender =
    Future<String?> Function(
      Uri endpoint,
      Map<String, String> headers,
      String body,
    );

/// Persists failed analytics requests and replays their original HTTP payload.
class PSAnalyticsOutbox {
  PSAnalyticsOutbox({
    required PSAnalyticsSender send,
    required void Function(Object error) onStorageError,
    bool Function(String body)? shouldRetry,
    Future<Directory> Function()? directory,
  }) : _send = send,
       _onStorageError = onStorageError,
       _shouldRetry = shouldRetry,
       _directory = directory ?? getApplicationSupportDirectory;

  final PSAnalyticsSender _send;
  final void Function(Object error) _onStorageError;
  final bool Function(String body)? _shouldRetry;
  final Future<Directory> Function() _directory;
  final _random = Random.secure();
  int _sequence = 0;
  Timer? _timer;
  Future<void>? _retrying;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(retryPending()),
    );
    unawaited(retryPending());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<String?> send(
    Uri endpoint,
    Map<String, String> headers,
    String body,
  ) async {
    final event = _AnalyticsRequest(endpoint, Map.unmodifiable(headers), body);
    final response = await _deliver(event);
    if (response != null || _shouldRetry?.call(body) == false) return response;

    try {
      final folder = await (await _folder()).create(recursive: true);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final suffix = _random.nextInt(1 << 32);
      final path = '${folder.path}/$stamp-${_sequence++}-$suffix.json';
      final temporary = File('$path.tmp');
      await temporary.writeAsString(jsonEncode(event.toJson()), flush: true);
      await temporary.rename(path);
    } catch (error) {
      _onStorageError(error);
    }
    return null;
  }

  Future<void> retryPending() => _retrying ??= _retryFiles().whenComplete(() {
    _retrying = null;
  });

  Future<void> _retryFiles() async {
    try {
      final folder = await _folder();
      if (!await folder.exists()) return;
      final pending = await folder
          .list(followLinks: false)
          .where((entity) => entity is File && entity.path.endsWith('.json'))
          .cast<File>()
          .toList();
      pending.sort((left, right) => left.path.compareTo(right.path));
      for (final file in pending) {
        try {
          final event = _AnalyticsRequest.fromJson(
            jsonDecode(await file.readAsString()),
          );
          if (_shouldRetry?.call(event.body) != false &&
              await _deliver(event) == null) {
            continue;
          }

          // Keep handled or excluded requests out of future scans.
          final delivered = await file.rename('${file.path}.sent');
          await delivered.delete();
        } catch (error) {
          _onStorageError(error);
        }
      }
    } catch (error) {
      _onStorageError(error);
    }
  }

  Future<String?> _deliver(_AnalyticsRequest event) async {
    try {
      return await _send(event.endpoint, event.headers, event.body);
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _folder() async =>
      Directory('${(await _directory()).path}/ps_event_outbox');
}

class _AnalyticsRequest {
  const _AnalyticsRequest(this.endpoint, this.headers, this.body);

  factory _AnalyticsRequest.fromJson(Object? json) {
    if (json case {
      'url': String url,
      'headers': Map headers,
      'body': String body,
    }) {
      final endpoint = Uri.parse(url);
      if ((endpoint.scheme == 'https' || endpoint.scheme == 'http') &&
          endpoint.host.isNotEmpty) {
        return _AnalyticsRequest(
          endpoint,
          Map<String, String>.from(headers),
          body,
        );
      }
    }
    throw const FormatException('Invalid pending analytics request');
  }

  final Uri endpoint;
  final Map<String, String> headers;
  final String body;

  Map<String, Object> toJson() => {
    'url': endpoint.toString(),
    'headers': headers,
    'body': body,
  };
}
