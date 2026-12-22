import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Keeps a record of errors in the app's data folder (errors.log), so a
/// problem on a learner's computer can be looked into afterwards. Records the
/// last screen opened too: a crash in the engine itself leaves no Dart error,
/// and the last screen shows where it happened.
class ErrorLog {
  static File? _file;

  static const _maxBytes = 512 * 1024;

  static Future<void> start() async {
    try {
      final folder = await getApplicationSupportDirectory();
      final file = File(p.join(folder.path, 'errors.log'));
      // Keep it small: start again once it grows past half a megabyte.
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        file.renameSync(p.join(folder.path, 'errors.old.log'));
      }
      _file = file;
    } on Object {
      return; // no log is better than no app
    }
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      write('Flutter error', details.exceptionAsString(), details.stack);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      write('Uncaught error', error, stack);
      debugPrint('$error\n$stack'); // still shown in a debug run
      return true;
    };
    write('Started', 'zedElearning Offline', null);
  }

  /// Notes the screen opened.
  static void screen(String location) =>
      _append('${DateTime.now().toIso8601String()} screen $location\n');

  static void write(String kind, Object error, StackTrace? stack) => _append(
    '${DateTime.now().toIso8601String()} $kind: $error\n'
    '${stack == null ? '' : '$stack\n'}',
  );

  static void _append(String text) {
    try {
      _file?.writeAsStringSync(text, mode: FileMode.append, flush: true);
    } on Object {
      // Never let logging break the app.
    }
  }
}
