import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:school_platform_windows/data/content_updates.dart';

class _TempPaths extends PathProviderPlatform {
  _TempPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

/// A content server that can misbehave the way real networks do.
class _FlakyServer {
  _FlakyServer(this.server);

  final HttpServer server;
  final files = <String, List<int>>{};

  /// Paths whose next response is cut off after this many bytes.
  final dropAfter = <String, int>{};

  /// Paths that reject a Range request once, as a stale CDN can.
  final rejectRanges = <String>{};
  final invalidRanges = <String>{};

  final rangeRequests = <String>[];

  /// Bytes sent, per path, to check nothing is downloaded twice.
  final sent = <String, int>{};

  Map<String, dynamic>? manifest;

  /// Called once a file has started sending.
  void Function(String path)? onSending;
  Future<void> Function(String path)? beforeSending;

  static Future<_FlakyServer> start() async {
    final context = SecurityContext()
      ..useCertificateChain('test/fixtures/localhost.crt')
      ..usePrivateKey('test/fixtures/localhost.key');
    final flaky = _FlakyServer(
      await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context),
    );
    flaky.server.listen(flaky._handle);
    return flaky;
  }

  Uri get website => Uri.parse('https://localhost:${server.port}');

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.path.replaceFirst('/api/offline/v1/', '');
    if (path == 'manifest.json') {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(manifest));
      await response.close();
      return;
    }
    final body = files[path];
    if (body == null) {
      response.statusCode = 404;
      await response.close();
      return;
    }
    var start = 0;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (range != null) {
      rangeRequests.add(path);
      if (rejectRanges.remove(path)) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        await response.close();
        return;
      }
      start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
      if (start >= body.length) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes */${body.length}',
        );
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes ${invalidRanges.remove(path) ? 0 : start}-${body.length - 1}/${body.length}',
      );
    }
    final part = body.sublist(start);
    await beforeSending?.call(path);
    response.contentLength = part.length;
    onSending?.call(path);
    final cut = dropAfter.remove(path);
    if (cut != null) {
      // Send the headers and some of the file, then cut the connection dead.
      final socket = await response.detachSocket();
      socket.add(part.sublist(0, cut));
      sent[path] = (sent[path] ?? 0) + cut;
      await socket.flush();
      socket.destroy();
      return;
    }
    response.add(part);
    sent[path] = (sent[path] ?? 0) + part.length;
    await response.close();
  }
}

List<int> bytes(int n, int seed) => List.generate(n, (i) => (i * seed) % 251);

String sha(List<int> data) => sha256.convert(data).toString();

void main() {
  late Directory support;
  late _FlakyServer server;

  setUp(() async {
    support = Directory.systemTemp.createTempSync('update_test');
    PathProviderPlatform.instance = _TempPaths(support.path);
    ContentUpdateService.retryDelay = (_) => const Duration(milliseconds: 10);
    ContentUpdateService.createClient = () =>
        HttpClient()
          ..badCertificateCallback = (_, host, _) => host == 'localhost';
    server = await _FlakyServer.start();
  });

  tearDown(() async {
    await server.server.close(force: true);
    support.deleteSync(recursive: true);
  });

  /// Publishes a release with a database and two media files.
  Map<String, List<int>> publish(String version, {int seed = 7}) {
    final database = [
      ...utf8.encode('SQLite format 3\u0000'),
      ...bytes(20000, seed),
    ];
    final picture = bytes(30000, 3);
    final video = bytes(400000, seed + 4);
    final gz = gzip.encode(database);
    server.files
      ..['files/$version/content.db'] = database
      ..['files/$version/content.db.gz'] = gz
      ..['files/$version/media/a.png'] = picture
      ..['files/$version/media/clip.mp4'] = video;
    server.manifest = {
      'format_version': 1,
      'version': version,
      'database': {
        'path': 'files/$version/content.db',
        'size': database.length,
        'sha256': sha(database),
      },
      'database_gzip': {
        'path': 'files/$version/content.db.gz',
        'size': gz.length,
        'sha256': sha(gz),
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
    return {'db': database, 'a.png': picture, 'clip.mp4': video};
  }

  ContentUpdateService service({int concurrency = 1}) => ContentUpdateService(
    websiteUri: server.website,
    maxConcurrentDownloads: concurrency,
  );

  test(
    'three transfers overlap and a dropped file resumes without lost bytes',
    () async {
      final content = publish('v1');
      final gate = Completer<void>();
      var started = 0;
      server.beforeSending = (_) async {
        started++;
        if (started == 3) gate.complete();
        await gate.future.timeout(const Duration(seconds: 5));
      };
      server.dropAfter['files/v1/media/clip.mp4'] = 150000;
      final updater = service(concurrency: 3);
      await updater.download(
        await updater.check(),
        onProgress: (received, total) {
          expect(received, inInclusiveRange(0, total));
        },
      );
      expect(started, 4);
      expect(
        server.sent['files/v1/media/clip.mp4'],
        content['clip.mp4']!.length,
      );
      for (final name in ['a.png', 'clip.mp4']) {
        expect(
          sha(
            File(
              p.join(support.path, 'pending-content-update', 'media', name),
            ).readAsBytesSync(),
          ),
          sha(content[name]!),
        );
      }
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isTrue,
      );
    },
  );

  test(
    'pause interrupts parallel retry waits and keeps completed files',
    () async {
      publish('v1');
      server.dropAfter['files/v1/media/clip.mp4'] = 1000;
      ContentUpdateService.retryDelay = (_) => const Duration(seconds: 60);
      final updater = service(concurrency: 3);
      await expectLater(
        updater
            .download(
              await updater.check(),
              onProgress: (_, _) {},
              onRetry: (_, _) => updater.pause(),
            )
            .timeout(const Duration(seconds: 5)),
        throwsA(isA<DownloadPaused>()),
      );
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isFalse,
      );
      ContentUpdateService.retryDelay = (_) => const Duration(milliseconds: 10);
      await service(
        concurrency: 3,
      ).download(await service().check(), onProgress: (_, _) {});
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isTrue,
      );
    },
  );

  test('survives the connection dropping mid-file, and resumes it', () async {
    final content = publish('v1');
    server.dropAfter['files/v1/media/clip.mp4'] = 150000;
    final retries = <Duration>[];

    final updater = service();
    await updater.download(
      await updater.check(),
      onProgress: (_, _) {},
      onRetry: (_, wait) => retries.add(wait),
    );

    expect(retries, hasLength(1));
    // The rest of the video was fetched with a Range request, not again.
    expect(server.sent['files/v1/media/clip.mp4'], content['clip.mp4']!.length);
    // The compressed database was used.
    expect(server.sent['files/v1/content.db'], isNull);
    expect(server.sent['files/v1/content.db.gz'], isNotNull);

    final staged = p.join(support.path, 'pending-content-update');
    expect(File(p.join(staged, 'update.ready')).existsSync(), isTrue);
    expect(File(p.join(staged, 'content.db')).readAsBytesSync(), content['db']);
    expect(
      File(p.join(staged, 'media', 'clip.mp4')).readAsBytesSync(),
      content['clip.mp4'],
    );

    // Installing moves everything into place.
    await activatePendingContentUpdate();
    expect(
      File(p.join(support.path, 'content.db')).readAsBytesSync(),
      content['db'],
    );
    expect(
      File(p.join(support.path, 'media', 'a.png')).readAsBytesSync(),
      content['a.png'],
    );
    expect(Directory(staged).existsSync(), isFalse);
    expect(await updater.isCurrent(await service().check()), isTrue);
  });

  test(
    'closing the service stops retrying and releases the download lock',
    () async {
      publish('v1');
      server.dropAfter['files/v1/media/clip.mp4'] = 1000;
      ContentUpdateService.retryDelay = (_) => const Duration(seconds: 60);
      final updater = service(concurrency: 3);
      final manifest = await updater.check();
      await expectLater(
        updater
            .download(
              manifest,
              onProgress: (_, _) {},
              onRetry: (_, _) => updater.close(),
            )
            .timeout(const Duration(seconds: 5)),
        throwsA(isA<DownloadPaused>()),
      );
      await service(concurrency: 3).download(manifest, onProgress: (_, _) {});
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isTrue,
      );
    },
  );

  test(
    'two Windows app windows cannot write the same download cache',
    () async {
      publish('v1');
      final started = Completer<void>();
      final release = Completer<void>();
      server.beforeSending = (_) async {
        if (!started.isCompleted) started.complete();
        await release.future;
      };
      final first = service();
      final manifest = await first.check();
      final running = first.download(manifest, onProgress: (_, _) {});
      await started.future;
      try {
        await expectLater(
          service()
              .download(manifest, onProgress: (_, _) {})
              .timeout(const Duration(seconds: 3)),
          throwsA(isA<ContentIntegrityException>()),
        );
      } finally {
        release.complete();
        await running;
      }
    },
    skip: !Platform.isWindows,
  );

  test('pauses and continues without downloading anything twice', () async {
    final content = publish('v1');
    final updater = service();
    final manifest = await updater.check();
    server.onSending = (path) {
      if (path.endsWith('clip.mp4')) updater.pause();
    };

    await expectLater(
      updater.download(manifest, onProgress: (_, _) {}),
      throwsA(isA<DownloadPaused>()),
    );
    expect(
      File(
        p.join(support.path, 'pending-content-update', 'update.ready'),
      ).existsSync(),
      isFalse,
    );

    server.onSending = null;
    await service().download(manifest, onProgress: (_, _) {});

    expect(
      server.sent['files/v1/media/a.png'],
      content['a.png']!.length,
      reason: 'finished before the pause, so not fetched again',
    );
    expect(
      File(
        p.join(support.path, 'pending-content-update', 'update.ready'),
      ).existsSync(),
      isTrue,
    );
  });

  test(
    'a new release mid-download keeps the files that did not change',
    () async {
      publish('v1');
      server.dropAfter['files/v1/media/clip.mp4'] = 1000;
      final updater = service();
      final first = await updater.check();
      // Give up after the drop, as if the app were closed.
      ContentUpdateService.retryDelay = (_) =>
          throw const SocketException('closed');
      await expectLater(
        updater.download(first, onProgress: (_, _) {}),
        throwsA(anything),
      );

      // The website publishes again: same picture, new video and database.
      final content = publish('v2', seed: 11);
      ContentUpdateService.retryDelay = (_) => const Duration(milliseconds: 10);
      final next = service();
      await next.download(await next.check(), onProgress: (_, _) {});

      expect(
        server.sent['files/v2/media/a.png'],
        isNull,
        reason: 'the picture is unchanged, so it was kept',
      );
      final staged = p.join(support.path, 'pending-content-update');
      expect(
        File(p.join(staged, 'media', 'clip.mp4')).readAsBytesSync(),
        content['clip.mp4'],
      );
      expect(
        File(p.join(staged, 'content.db')).readAsBytesSync(),
        content['db'],
      );
      expect(
        Directory(
          staged,
        ).listSync(recursive: true).where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
    },
  );

  test('a corrupted file is caught, not installed', () async {
    publish('v1');
    server.files['files/v1/media/a.png'] = bytes(30000, 99); // wrong content
    final updater = service();

    await expectLater(
      updater.download(await updater.check(), onProgress: (_, _) {}),
      throwsA(isA<FormatException>()),
    );
    expect(
      File(
        p.join(support.path, 'pending-content-update', 'update.ready'),
      ).existsSync(),
      isFalse,
    );
  });

  test('a missing server file fails without retrying forever', () async {
    publish('v1');
    server.files.remove('files/v1/media/a.png');
    final retries = <Duration>[];
    final updater = service();

    await expectLater(
      updater.download(
        await updater.check(),
        onProgress: (_, _) {},
        onRetry: (_, wait) => retries.add(wait),
      ),
      throwsA(isA<HttpException>()),
    );
    expect(retries, isEmpty);
    expect(
      File(
        p.join(support.path, 'pending-content-update', 'update.ready'),
      ).existsSync(),
      isFalse,
    );
  });

  test('a rejected range restarts that file from the beginning', () async {
    final content = publish('v1');
    const path = 'files/v1/media/a.png';
    server.rejectRanges.add(path);
    final target = p.join(
      support.path,
      'pending-content-update',
      'media',
      'a.png.${sha(content['a.png']!).substring(0, 16)}.part',
    );
    File(target)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes(1000, 5));

    final updater = service();
    await updater.download(await updater.check(), onProgress: (_, _) {});

    expect(
      server.rangeRequests.where((request) => request == path),
      hasLength(1),
    );
    expect(server.sent[path], content['a.png']!.length);
    expect(
      File(
        p.join(support.path, 'pending-content-update', 'media', 'a.png'),
      ).readAsBytesSync(),
      content['a.png'],
    );
  });

  test(
    'a zero-byte media file downloads without a partial file to remove',
    () async {
      publish('v1');
      const path = 'files/v1/media/empty.mp4';
      const relative = 'media/empty.mp4';
      const empty = <int>[];
      server.files[path] = empty;
      (server.manifest!['files'] as List).add({
        'path': relative,
        'url': path,
        'size': 0,
        'sha256': sha(empty),
      });

      final updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});

      final downloaded = File(
        p.join(support.path, 'pending-content-update', 'media', 'empty.mp4'),
      );
      expect(downloaded.existsSync(), isTrue);
      expect(await downloaded.length(), 0);
      expect(server.sent[path], 0);
    },
  );

  test(
    'a server file that disagrees with its manifest fails clearly',
    () async {
      final content = publish('v1');
      const path = 'files/v1/media/a.png';
      server.files[path] = bytes(1000, 9);
      final expectedHash = sha(content['a.png']!);
      final partial = File(
        p.join(
          support.path,
          'pending-content-update',
          'media',
          'a.png.${expectedHash.substring(0, 16)}.part',
        ),
      )..createSync(recursive: true);
      partial.writeAsBytesSync(bytes(2000, 4));
      final retries = <Duration>[];
      final updater = service();

      await expectLater(
        updater.download(
          await updater.check(),
          onProgress: (_, _) {},
          onRetry: (_, wait) => retries.add(wait),
        ),
        throwsA(
          isA<ContentIntegrityException>().having(
            (error) => error.message,
            'message',
            allOf(contains('1000 bytes'), contains('30000 bytes')),
          ),
        ),
      );
      expect(retries, isEmpty);
    },
  );

  test(
    'an optimized image recovers through binary transport automatically',
    () async {
      final content = publish('v1');
      const oldPath = 'files/v1/media/a.png';
      final token = utf8
          .encode('media/a.png')
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final rawPath = 'files/v1/raw/$token';
      server.files[oldPath] = bytes(1000, 9);
      server.files[rawPath] = content['a.png']!;
      final updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});
      final downloaded = File(
        p.join(support.path, 'pending-content-update', 'media', 'a.png'),
      );
      expect(sha(await downloaded.readAsBytes()), sha(content['a.png']!));
      expect(server.sent[rawPath], content['a.png']!.length);
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isTrue,
      );
    },
  );

  test(
    'binary corruption retries once and never activates bad content',
    () async {
      publish('v1');
      const rawPath = 'files/v1/raw/abcdef';
      final entry =
          (server.manifest!['files'] as List).first as Map<String, dynamic>;
      entry['url'] = rawPath;
      // Same size, wrong hash: size checks alone must not permit installation.
      server.files[rawPath] = bytes(entry['size'] as int, 99);
      final updater = service();
      await expectLater(
        updater.download(await updater.check(), onProgress: (_, _) {}),
        throwsFormatException,
      );
      expect(server.sent[rawPath], 2 * (entry['size'] as int));
      expect(
        File(
          p.join(support.path, 'pending-content-update', 'update.ready'),
        ).existsSync(),
        isFalse,
      );
    },
  );

  test(
    'an invalid resume range automatically restarts just that file',
    () async {
      final content = publish('v1');
      const rawPath = 'files/v1/raw/abcdef';
      final entry =
          (server.manifest!['files'] as List).first as Map<String, dynamic>;
      entry['url'] = rawPath;
      server.files[rawPath] = content['a.png']!;
      server.invalidRanges.add(rawPath);
      final hash = sha(content['a.png']!);
      final partial = File(
        p.join(
          support.path,
          'pending-content-update',
          'media',
          'a.png.${hash.substring(0, 16)}.part',
        ),
      );
      partial.createSync(recursive: true);
      partial.writeAsBytesSync(content['a.png']!.sublist(0, 2000));
      final updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});
      expect(
        sha(
          File(
            p.join(support.path, 'pending-content-update', 'media', 'a.png'),
          ).readAsBytesSync(),
        ),
        hash,
      );
      expect(
        server.rangeRequests.where((path) => path == rawPath),
        hasLength(1),
      );
    },
  );

  test(
    'unpublished media stays cached and is reused if it is republished',
    () async {
      final original = publish('v1');
      var updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});
      await activatePendingContentUpdate();

      // The online publication no longer lists the lesson's files. The new
      // database is authoritative, while cached media can remain on disk.
      publish('v2', seed: 11);
      server.manifest!['files'] = <Map<String, dynamic>>[];
      updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});
      await activatePendingContentUpdate();
      final cachedImage = File(p.join(support.path, 'media', 'a.png'));
      expect(cachedImage.readAsBytesSync(), original['a.png']);

      // If online publishing brings the same image back, verify and reuse it.
      publish('v3');
      updater = service();
      await updater.download(await updater.check(), onProgress: (_, _) {});

      expect(server.sent['files/v3/media/a.png'], isNull);
      expect(cachedImage.readAsBytesSync(), original['a.png']);
    },
  );
}
