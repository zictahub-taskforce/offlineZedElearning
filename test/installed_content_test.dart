import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:school_platform_windows/data/content_updates.dart';
import 'package:school_platform_windows/state/update_checker.dart';

class _TempPaths extends PathProviderPlatform {
  _TempPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

/// Serves a manifest and its files, and counts what is downloaded.
class TestServer {
  TestServer(this.server);
  final HttpServer server;
  final files = <String, List<int>>{};
  final sent = <String>[];
  Map<String, dynamic>? manifest;

  static Future<TestServer> start() async {
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/localhost.crt')
      ..usePrivateKey('test/fixtures/localhost.key');
    final s = TestServer(
      await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context),
    );
    s.server.listen((request) async {
      final path = request.uri.path.replaceFirst('/api/offline/v1/', '');
      final response = request.response;
      if (path == 'manifest.json') {
        response.write(jsonEncode(s.manifest));
      } else if (s.files[path] case final body?) {
        s.sent.add(path);
        response.add(body);
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    return s;
  }

  Uri get website => Uri.parse('https://localhost:${server.port}');
}

String sha(List<int> data) => sha256.convert(data).toString();

/// A release with a database and two media files.
Map<String, dynamic> release(
  TestServer server,
  String version, {
  required List<int> picture,
  required List<int> video,
}) {
  final db = [...utf8.encode('SQLite format 3\u0000'), ...utf8.encode(version)];
  server.files
    ..['files/$version/content.db'] = db
    ..['files/$version/media/a.png'] = picture
    ..['files/$version/media/clip.mp4'] = video;
  return server.manifest = {
    'format_version': 1,
    'version': version,
    'database': {
      'path': 'files/$version/content.db',
      'size': db.length,
      'sha256': sha(db),
    },
    'files': [
      for (final (name, data) in [('a.png', picture), ('clip.mp4', video)])
        {
          'path': 'media/$name',
          'url': 'files/$version/media/$name',
          'size': data.length,
          'sha256': sha(data),
        },
    ],
  };
}

void main() {
  late Directory support;
  late Directory app;
  late TestServer server;
  final picture = List.generate(3000, (i) => i % 7);
  final video = List.generate(9000, (i) => i % 11);

  setUp(() async {
    support = Directory.systemTemp.createTempSync('installed_support');
    app = Directory.systemTemp.createTempSync('installed_app');
    PathProviderPlatform.instance = _TempPaths(support.path);
    appFolderLocator = () => app.path;
    ContentUpdateService.retryDelay = (_) => const Duration(milliseconds: 5);
    ContentUpdateService.createClient = () =>
        HttpClient()
          ..badCertificateCallback = (_, host, _) => host == 'localhost';
    server = await TestServer.start();
  });

  tearDown(() async {
    await server.server.close(force: true);
    support.deleteSync(recursive: true);
    app.deleteSync(recursive: true);
  });

  /// Lays out the app folder as the installer does, with [manifest]'s content.
  void install(Map<String, dynamic> manifest) {
    File(
      p.join(app.path, 'content-manifest.json'),
    ).writeAsStringSync(jsonEncode(manifest));
    final db = File(
      p.joinAll([
        app.path,
        'data',
        'flutter_assets',
        'assets',
        'sqlite_db_files',
        'sqlLiteElearning.db',
      ]),
    )..createSync(recursive: true);
    db.writeAsBytesSync(server.files[manifest['database']['path']]!);
    for (final file in manifest['files'] as List) {
      File(p.join(app.path, file['path']))
        ..createSync(recursive: true)
        ..writeAsBytesSync(server.files[file['url']]!);
    }
  }

  test('straight after installing, the content counts as current', () async {
    install(release(server, 'v1', picture: picture, video: video));
    final updater = ContentUpdateService(websiteUri: server.website);

    expect(await updater.isCurrent(await updater.check()), isTrue);
  });

  test(
    'the first update downloads only what changed since the installer',
    () async {
      install(release(server, 'v1', picture: picture, video: video));
      final newVideo = List.generate(9000, (i) => i % 13);
      release(server, 'v2', picture: picture, video: newVideo);
      server.sent.clear();

      final updater = ContentUpdateService(websiteUri: server.website);
      await updater.download(await updater.check(), onProgress: (_, _) {});

      expect(
        server.sent,
        containsAll(['files/v2/content.db', 'files/v2/media/clip.mp4']),
      );
      expect(
        server.sent,
        isNot(contains('files/v2/media/a.png')),
        reason: 'the installer already has this picture',
      );
    },
  );

  test('a newer installer replaces older downloaded content', () async {
    // This computer downloaded v1 from the website...
    final v1 = release(server, 'v1', picture: picture, video: video);
    final updater = ContentUpdateService(websiteUri: server.website);
    await updater.download(await updater.check(), onProgress: (_, _) {});
    await activatePendingContentUpdate();
    expect(File(p.join(support.path, 'content.db')).existsSync(), isTrue);

    // ...then a USB installer with v2 is installed over it.
    install(release(server, 'v2', picture: picture, video: video));
    await preferNewInstallerContent();

    expect(
      File(p.join(support.path, 'content.db')).existsSync(),
      isFalse,
      reason: 'the installer database is used again',
    );
    expect(
      File(p.join(support.path, 'media', 'a.png')).existsSync(),
      isTrue,
      reason: 'downloaded media stays cached for reuse',
    );
    expect((await installedContent())!.version, 'v2');

    // Updates downloaded after that are kept: the installer was already seen.
    v1['version'] = 'v3';
    File(
      p.join(support.path, 'content-manifest.json'),
    ).writeAsStringSync(jsonEncode(v1));
    File(p.join(support.path, 'content.db')).writeAsStringSync('v3');
    await preferNewInstallerContent();
    expect(File(p.join(support.path, 'content.db')).existsSync(), isTrue);
  });

  test(
    'the background check announces new content, and nothing when current',
    () async {
      install(release(server, 'v1', picture: picture, video: video));
      final checker = UpdateChecker();
      // The checker reads the saved website address; point it at the test server.
      ContentServerSettings.testWebsite = server.website;
      addTearDown(() => ContentServerSettings.testWebsite = null);

      await checker.checkNow();
      expect(checker.available, isNull);
      expect(checker.showBanner, isFalse);

      release(server, 'v2', picture: picture, video: video);
      await checker.checkNow();
      expect(checker.available?.version, 'v2');
      expect(checker.showBanner, isTrue);

      checker.dismiss();
      expect(checker.showBanner, isFalse);
      await checker.checkNow(); // same release: stays dismissed
      expect(checker.showBanner, isFalse);
    },
  );

  test('the background check is silent without internet', () async {
    ContentServerSettings.testWebsite = Uri.parse('https://localhost:1');
    addTearDown(() => ContentServerSettings.testWebsite = null);
    final checker = UpdateChecker();

    await checker.checkNow();

    expect(checker.available, isNull);
    expect(checker.showBanner, isFalse);
  });
}
