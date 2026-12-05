import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Private device storage isolated by API endpoint, signed-in student and session.
class BoardDraftStore {
  BoardDraftStore(String endpoint, int student, int session,
      {Future<Directory> Function()? supportDirectory})
      : _key = Uri.encodeComponent('$endpoint/$student/$session'),
        _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  static final _tasks = <String, Future<void>>{};
  final String _key;
  final Future<Directory> Function() _supportDirectory;

  Future<File> _file() async {
    final root = await _supportDirectory();
    return File('${root.path}/board-drafts/$_key.json');
  }

  Future<Map?> read() async {
    await _tasks[_key];
    final file = await _file();
    if (!await file.exists()) return null;
    if (await file.length() > 2 * 1024 * 1024) {
      throw const FormatException('板书草稿过大');
    }
    final data = jsonDecode(await file.readAsString());
    return data is Map ? data : null;
  }

  Future<void> save(Map? draft) {
    // Encode before enqueueing so a later edit cannot mutate this snapshot.
    final data = draft == null ? null : jsonEncode(draft);
    final previous = _tasks[_key] ?? Future<void>.value();
    late final Future<void> tail;
    final task = previous.then((_) async {
      final file = await _file();
      if (data == null) {
        if (await file.exists()) await file.delete();
        return;
      }
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(data, flush: true);
      await temporary.rename(file.path);
    });
    tail = task
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() {
      if (identical(_tasks[_key], tail)) _tasks.remove(_key);
    });
    _tasks[_key] = tail;
    return task;
  }
}
