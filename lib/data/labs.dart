import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A virtual lab: an interactive simulation from the web platform.
class Lab {
  const Lab({
    required this.id,
    required this.subject,
    required this.title,
    required this.description,
    required this.file,
  });

  factory Lab.fromJson(Map<String, dynamic> json) => Lab(
    id: json['id'] as String,
    subject: json['subject'] as String,
    title: json['title'] as String,
    description: json['description'] as String,
    file: json['file'] as String,
  );

  final String id;
  final String subject;
  final String title;
  final String description;

  /// The lab's page, relative to the labs folder.
  final String file;
}

/// The labs built by `tool/build_labs.py`, and a local web server to show
/// them. Labs are web pages that load files by relative path, which browsers
/// block on file:// addresses, so they are served over http from this
/// computer only.
class LabLibrary {
  LabLibrary._(this.labs, this._root);

  /// No labs: shown when the app was built without them.
  LabLibrary.none() : labs = const [], _root = '';

  /// Uses app-support overrides first, then the labs shipped with the app.
  static Future<LabLibrary> load({String? extraRoot}) async {
    final roots = [
      ?extraRoot,
      p.join(p.dirname(Platform.resolvedExecutable), 'labs'),
    ];
    for (final root in roots) {
      final index = File(p.join(root, 'labs.json'));
      if (!index.existsSync()) continue;
      final list = jsonDecode(await index.readAsString()) as List;
      return LabLibrary._([
        for (final json in list.cast<Map<String, dynamic>>())
          if (File(p.join(root, json['file'] as String)).existsSync())
            Lab.fromJson(json),
      ], root);
    }
    return LabLibrary.none();
  }

  final List<Lab> labs;
  final String _root;
  HttpServer? _server;

  bool get isEmpty => labs.isEmpty;

  /// Resolve authored website links against the installed catalogue.
  static String? offlineRoute(String url, List<Lab> labs) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.hasScheme && !['http', 'https'].contains(uri.scheme)) return null;
    if (uri.hasAuthority &&
        ![
          'elearningzambia.com',
          'www.elearningzambia.com',
        ].contains(uri.host.toLowerCase())) {
      return null;
    }
    final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
    if (parts.contains('..')) return null;
    if (parts.length == 3 && parts.first == 'lab-viewer') {
      final subject = parts[1] == 'math'
          ? 'mathematics'
          : parts[1].toLowerCase();
      final index = labs.indexWhere(
        (lab) => lab.id == parts[2] && lab.subject.toLowerCase() == subject,
      );
      return index < 0 ? '/labs' : '/lab/$index';
    }
    if (parts.length == 1 &&
        (parts.first == 'virtual-labs' || parts.first.endsWith('-vlabs'))) {
      return '/labs';
    }
    if (parts.isNotEmpty &&
        (parts.first == 'public_html' ||
            parts.first == 'labs' ||
            parts.last.endsWith('.html'))) {
      final path = parts.join('/');
      final index = labs.indexWhere(
        (lab) =>
            path == lab.file ||
            path == 'public_html/${lab.file}' ||
            path == 'labs/${lab.file}',
      );
      if (index >= 0) return '/lab/$index';
      if (parts.first == 'public_html' || parts.first == 'labs') return '/labs';
    }
    return null;
  }

  List<String> get subjects => {for (final l in labs) l.subject}.toList();

  /// The address of [lab], starting the server the first time.
  Future<Uri> address(Lab lab) async {
    final server = _server ??= await _serve();
    return Uri(
      scheme: 'http',
      host: server.address.address,
      port: server.port,
      pathSegments: p.posix.split(lab.file),
    );
  }

  Future<void> close() async => _server?.close(force: true);

  Future<HttpServer> _serve() async {
    // Loopback only: nothing on the network can reach it.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final root = p.canonicalize(_root);
    server.listen((request) async {
      final response = request.response;
      try {
        final relative = p.joinAll(request.uri.pathSegments);
        final path = p.canonicalize(p.join(root, relative));
        final file = File(path);
        if (!p.isWithin(root, path) || !file.existsSync()) {
          response.statusCode = HttpStatus.notFound;
        } else {
          response.headers
            ..contentType = _type(path)
            ..set(HttpHeaders.cacheControlHeader, 'no-cache');
          await response.addStream(file.openRead());
        }
      } on Object {
        response.statusCode = HttpStatus.internalServerError;
      }
      await response.close();
    });
    return server;
  }

  static ContentType _type(String path) =>
      switch (p.extension(path).toLowerCase()) {
        '.html' || '.htm' => ContentType.html,
        '.xhtml' => ContentType('application', 'xhtml+xml', charset: 'utf-8'),
        '.js' || '.mjs' => ContentType('text', 'javascript', charset: 'utf-8'),
        '.css' => ContentType('text', 'css', charset: 'utf-8'),
        '.json' => ContentType.json,
        '.svg' => ContentType('image', 'svg+xml'),
        '.png' => ContentType('image', 'png'),
        '.jpg' || '.jpeg' || '.jfif' => ContentType('image', 'jpeg'),
        '.gif' => ContentType('image', 'gif'),
        '.webp' => ContentType('image', 'webp'),
        '.mp4' => ContentType('video', 'mp4'),
        '.mp3' => ContentType('audio', 'mpeg'),
        '.wav' => ContentType('audio', 'wav'),
        '.woff2' => ContentType('font', 'woff2'),
        '.woff' => ContentType('font', 'woff'),
        '.ttf' => ContentType('font', 'ttf'),
        _ => ContentType.binary,
      };
}
