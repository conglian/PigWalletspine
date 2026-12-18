import 'dart:convert';
import 'dart:io';

/// Account-scoped records for failed FA requests awaiting their final attempt.
class FortuneRetryStore {
  FortuneRetryStore(this._directory);

  static final _operations = <String, Future<void>>{};

  final Future<Directory?> Function() _directory;
  late final _file = _resolveFile();

  Future<File?> _resolveFile() async {
    final directory = await _directory();
    return directory == null
        ? null
        : File('${directory.absolute.path}/pending_retries.json');
  }

  Future<Map<String, Map<String, dynamic>>> snapshot() =>
      _withFile(<String, Map<String, dynamic>>{}, _read);

  Future<void> put(String key, Map<String, Object?> record) =>
      _withFile<void>(null, (file) async {
        final records = await _read(file);
        records[key] = record;
        await _replace(file, records);
      });

  /// Claims a pending retry before sending it, so a restart cannot resend it.
  Future<bool> remove(String key) => _withFile(false, (file) async {
    final records = await _read(file);
    if (records.remove(key) == null) return false;
    await _replace(file, records);
    return true;
  });

  Future<T> _withFile<T>(T fallback, Future<T> Function(File) operation) async {
    try {
      final file = await _file;
      if (file == null) return fallback;
      final path = file.path;
      final previous = _operations[path] ?? Future<void>.value();
      final work = previous.then((_) => operation(file));
      final barrier = work.then<void>((_) {}, onError: (Object _) {});
      _operations[path] = barrier;
      try {
        return await work;
      } finally {
        if (identical(_operations[path], barrier)) _operations.remove(path);
      }
    } catch (_) {
      return fallback;
    }
  }

  static Future<Map<String, Map<String, dynamic>>> _read(File file) async {
    if (!await file.exists()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.value case final Map<String, dynamic> record)
            entry.key: record,
      };
    } on FormatException {
      return {};
    }
  }

  static Future<void> _replace(
    File file,
    Map<String, Map<String, dynamic>> records,
  ) async {
    final temporary = File('${file.path}.tmp');
    try {
      if (records.isEmpty) {
        await file.delete();
      } else {
        await file.parent.create(recursive: true);
        await temporary.writeAsString(jsonEncode(records), flush: true);
        await temporary.rename(file.path);
      }
    } finally {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {
        // A temporary file is never eligible for replay.
      }
    }
  }
}
