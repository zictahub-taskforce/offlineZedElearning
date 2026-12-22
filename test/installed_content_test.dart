import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:school_platform_windows/data/content_updates.dart';
import 'package:school_platform_windows/screens/content_update_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    SharedPreferences.setMockInitialValues({});
    ContentServerSettings.testWebsite = server.website;
    // Widget tests block the network; these talk to their own local server.
    HttpOverrides.global = null;
  });

  tearDown(() async {
    ContentServerSettings.testWebsite = null;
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
    addTearDown(() => ContentServerSettings.testWebsite = null);
    final checker = UpdateChecker();

    await checker.checkNow();

    expect(checker.available, isNull);
    expect(checker.showBanner, isFalse);
  });

  group('the download belongs to the app, not the page', () {
    testWidgets('leaving the update page does not stop the download', (
      tester,
    ) async {
      install(release(server, 'v1', picture: picture, video: video));
      release(server, 'v2', picture: picture, video: List.filled(9000, 3));
      final updates = UpdateChecker();
      await tester.runAsync(updates.checkNow);

      Widget app(Widget page) => ChangeNotifierProvider.value(
        value: updates,
        child: MaterialApp(home: Scaffold(body: page)),
      );
      // Real time throughout, so the download's network calls run.
      await tester.runAsync(() async {
        await tester.pumpWidget(
          app(const ContentUpdateScreen(autoDownload: true)),
        );
        await tester.pump(); // the download starts after the first frame
        expect(updates.status, UpdateStatus.downloading);
        // The learner goes to another page straight away.
        await tester.pumpWidget(app(const Text('Another page')));
        for (var i = 0; i < 300 && !updates.readyToInstall; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      expect(updates.status, UpdateStatus.readyToInstall);
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isTrue,
      );
    });
  });

  test('progress starts from what is already downloaded', () async {
    final v1 = release(server, 'v1', picture: picture, video: video);
    // An earlier attempt got part of the video before stopping.
    final staged = p.join(support.path, 'pending-content-update');
    final videoHash = (v1['files'] as List).last['sha256'] as String;
    File(p.join(staged, 'media', 'clip.mp4.${videoHash.substring(0, 16)}.part'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(video.sublist(0, 6000));
    File(
      p.join(staged, 'download-manifest.json'),
    ).writeAsStringSync(jsonEncode(ContentManifest.fromJson(v1).toJson()));
    final first = <int>[];

    final updater = ContentUpdateService(websiteUri: server.website);
    await updater.download(
      await updater.check(),
      onProgress: (received, _) => first.add(received),
    );

    expect(first.first, greaterThanOrEqualTo(6000), reason: 'not from zero');
    expect(server.sent, contains('files/v1/media/clip.mp4'));
  });

  test(
    'a download cut off by closing the app carries on at the next start',
    () async {
      release(server, 'v1', picture: picture, video: video);
      SharedPreferences.setMockInitialValues({'content_download_wanted': true});

      final updates = UpdateChecker(firstCheck: Duration.zero)..start();
      addTearDown(updates.dispose);
      for (var i = 0; i < 200 && !updates.readyToInstall; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(updates.status, UpdateStatus.readyToInstall);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'content_download_wanted',
        ),
        isNull,
      );
    },
  );

  test('a paused download stays paused after a restart', () async {
    release(server, 'v1', picture: picture, video: video);
    final updates = UpdateChecker();
    await updates.checkNow();
    unawaited(updates.download());
    await updates.pause();
    for (
      var i = 0;
      i < 100 && updates.status == UpdateStatus.downloading;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(updates.status, UpdateStatus.paused);

    final restarted = UpdateChecker(firstCheck: Duration.zero)..start();
    addTearDown(restarted.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      restarted.status,
      UpdateStatus.available,
      reason: 'offered, not started',
    );
  });

  test('a download started without internet waits for it', () async {
    final updates = UpdateChecker();
    final download = updates.download();
    // Nothing published yet: the website can't give a release.
    for (var i = 0; i < 500 && updates.retrying == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(updates.status, UpdateStatus.downloading);
    expect(updates.retrying, contains('Waiting for the internet'));

    // The connection comes back.
    release(server, 'v1', picture: picture, video: video);
    await download;
    expect(updates.status, UpdateStatus.readyToInstall);
  });
}
