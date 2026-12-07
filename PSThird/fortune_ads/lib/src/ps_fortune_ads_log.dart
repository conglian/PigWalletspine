import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 将结构化请求日志输出到控制台和轮转文件。
class PSFortuneAdsLog {
  PSFortuneAdsLog({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static final instance = PSFortuneAdsLog();
  static const _maxBytes = 256 * 1024;
  static const _arrayEnd = '\n]\n';
  static const _encoder = JsonEncoder.withIndent('  ');

  final Future<Directory> Function() _directory;
  Future<void> _pending = Future<void>.value();
  File? _file;
  bool _reportedFileError = false;

  Future<void> write(Map<String, Object?> fields) {
    final entry = _format({
      ...fields,
      if (fields['result'] case final String result) 'result': _decode(result),
    });
    debugPrint(entry);
    // 启动请求并行返回，日志追加和轮转按顺序写入。
    return _pending = _pending.then((_) => _append(entry));
  }

  Future<void> _append(String entry) async {
    try {
      final file = _file ??= await _open();
      final row = '  ${entry.replaceAll('\n', '\n  ')}';
      var contents = '[\n$row$_arrayEnd';
      if (await file.exists()) {
        final fits =
            await file.length() + utf8.encode(row).length + 2 <= _maxBytes;
        final previous = fits ? await file.readAsString() : '';
        if (previous.startsWith('[\n') && previous.endsWith(_arrayEnd)) {
          final previousRows = previous.substring(
            0,
            previous.length - _arrayEnd.length,
          );
          contents = '$previousRows,\n$row$_arrayEnd';
        } else {
          await file.rename('${file.path}.1');
        }
      }
      // 以完整的 JSON 数组替换旧文件，便于重启后直接读取。
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(contents, flush: true);
      await temporary.rename(file.path);
    } catch (error) {
      if (_reportedFileError) return;
      _reportedFileError = true;
      debugPrint(
        _format({
          'event': 'failed',
          'source': 'logFile',
          'type': error.runtimeType.toString(),
        }),
      );
    }
  }

  Future<File> _open() async {
    final root = await _directory();
    final environment = kDebugMode ? 'debug' : 'production';
    final directory = await Directory(
      '${root.path}/fortune_ads/$environment',
    ).create(recursive: true);
    final file = File('${directory.path}/requests.json');
    debugPrint(_format({'event': 'logFile', 'path': file.path}));
    return file;
  }

  static String _format(Map<String, Object?> fields) => _encoder.convert({
    'tag': 'FortuneAds',
    'timestamp': DateTime.now().toUtc().toIso8601String(),
    ...fields,
  });

  static Object? _decode(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return text;
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      return text;
    }
  }
}
