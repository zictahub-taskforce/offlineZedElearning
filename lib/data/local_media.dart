import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Finds downloaded copies of platform images and videos, so lessons work
/// without internet. `tool/download_media.py` fetches the files.
class LocalMedia {
  LocalMedia._();

  static List<String> _roots = const [];

  /// Looks beside the executable first (media shipped with the app), then in
  /// the app's data folder (media added later).
  static Future<void> initialize() async {
    final support = await getApplicationSupportDirectory();
    _roots = [
      p.join(support.path, 'media'),
      p.join(p.dirname(Platform.resolvedExecutable), 'media'),
    ];
  }

  /// The local copy of [url], or null if there isn't one and it has to be streamed.
  static File? find(String url) {
    final String path;
    try {
      var value = Uri.decodeComponent(Uri.parse(url).path);
      value = value
          .replaceFirst(RegExp(r'^/?storage/'), '')
          .replaceFirst(RegExp(r'^/'), '');
      if (value.startsWith('practicalactivities/')) value = 'uploads/$value';
      path = value;
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
    if (path.isEmpty ||
        p.isAbsolute(path) ||
        path.contains('\\') ||
        path.contains(':') ||
        p.split(path).contains('..')) {
      return null;
    }
    for (final root in _roots) {
      final file = File(p.join(root, p.normalize(path)));
      if (file.existsSync()) return file;
      if (!path.startsWith('uploads/') && !path.startsWith('mediafiles/')) {
        final legacy = File(p.join(root, 'uploads', p.normalize(path)));
        if (legacy.existsSync()) return legacy;
      }
    }
    return null;
  }
}
