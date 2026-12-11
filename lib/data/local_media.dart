import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '/app_constants.dart';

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
      p.join(p.dirname(Platform.resolvedExecutable), 'media'),
      p.join(support.path, 'media'),
    ];
  }

  /// The local copy of [url], or null if there isn't one and it has to be streamed.
  static File? find(String url) {
    if (!url.startsWith(FFAppConstants.mediaBaseUrl)) return null;
    final String path;
    try {
      path = Uri.decodeFull(url.substring(FFAppConstants.mediaBaseUrl.length));
    } on ArgumentError {
      return null;
    }
    if (path.isEmpty || p.split(path).contains('..')) return null;
    for (final root in _roots) {
      final file = File(p.join(root, p.normalize(path)));
      if (file.existsSync()) return file;
    }
    return null;
  }
}
