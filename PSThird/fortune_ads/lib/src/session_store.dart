import 'dart:convert';
import 'dart:io';

/// 保存任务落地页退出后的待核验记录、任务 ID 映射和已发放记录。
/// 上层提供按环境和用户区分的目录，记录独立于素材缓存。
class FortuneSessionStore {
  FortuneSessionStore(this._directory);

  final Future<Directory?> Function() _directory;
  Future<void> _writes = Future<void>.value();

  Future<File?> _file() async {
    final directory = await _directory();
    return directory == null
        ? null
        : File('${directory.path}/landing_state.json');
  }

  /// 等待排队写入完成后读取快照。文件缺失或损坏时返回空记录。
  Future<Map<String, dynamic>> read() async {
    try {
      await _writes;
      final file = await _file();
      if (file == null || !await file.exists()) return {};
      final contents = jsonDecode(await file.readAsString());
      return contents is Map<String, dynamic> ? contents : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> write(Map<String, Object?> data) {
    final contents = jsonEncode(data);
    return _writes = _writes.then((_) async {
      try {
        final file = await _file();
        if (file == null) return;
        // 先完整写入临时文件，再原子替换记录，避免恢复时读到半份 JSON。
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(contents, flush: true);
        await temporary.rename(file.path);
      } catch (_) {
        // 存储不可用时，当前进程仍可处理内存中的会话。
      }
    });
  }
}
