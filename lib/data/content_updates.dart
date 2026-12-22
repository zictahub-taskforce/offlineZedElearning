import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The configured live content endpoint. A local override is stored on this
/// computer; fresh installs use the production URL by default.
class ContentServerSettings {
  ContentServerSettings._();

  static const _preferenceKey = 'content_server_website_url';
  static const _legacyPreferenceKey = 'content_server_base_url';
  static const defaultWebsiteUrl = String.fromEnvironment(
    'OFFLINE_WEBSITE_URL',
    defaultValue: 'https://elearningzambia.com',
  );

  /// Used instead of the saved address, in tests.
  static Uri? testWebsite;

  static Future<Uri> load() async {
    if (testWebsite case final website?) return website;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_preferenceKey);
    final legacy = prefs.getString(_legacyPreferenceKey);
    try {
      final value = validate(saved ?? legacy ?? defaultWebsiteUrl);
      if (saved == null && legacy != null) {
        await prefs.setString(_preferenceKey, value.toString());
        await prefs.remove(_legacyPreferenceKey);
      }
      return value;
    } on FormatException {
      final fallback = validate(defaultWebsiteUrl);
      await prefs.setString(_preferenceKey, fallback.toString());
      await prefs.remove(_legacyPreferenceKey);
      return fallback;
    }
  }

  static Uri validate(String value) {
    var text = value.trim();
    if (!text.contains('://')) text = 'https://$text';
    var uri = Uri.tryParse(text);
    if (uri != null &&
        (uri.path == '/api/offline/v1' || uri.path == '/api/offline/v1/')) {
      // Migrate addresses saved by earlier builds, which showed the API path.
      uri = uri.replace(path: '');
    }
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Enter the website address only, such as https://elearningzambia.com.',
      );
    }
    return uri.replace(path: '');
  }

  static Uri apiBase(Uri website) => website.replace(path: '/api/offline/v1/');

  static String websiteUrl(Uri website) =>
      website.toString().replaceFirst(RegExp(r'/$'), '');

  static Future<void> save(Uri value) async {
    final prefs = await SharedPreferences.getInstance();
    final website = validate(value.toString());
    await prefs.setString(_preferenceKey, websiteUrl(website));
    await prefs.remove(_legacyPreferenceKey);
  }
}

/// The remote manifest contains a prebuilt, content-only SQLite database and
/// individual media/lab files. It must never contain learner records.
class ContentManifest {
  const ContentManifest({
    required this.version,
    required this.databasePath,
    required this.databaseSha256,
    required this.databaseSize,
    required this.files,
    this.databaseGzip,
  });

  factory ContentManifest.fromJson(Map<String, dynamic> json) {
    if (json['format_version'] != 1) {
      throw const FormatException(
        'This content update format is not supported.',
      );
    }
    final version = json['version'];
    final database = json['database'];
    final rawFiles = json['files'];
    if (version is! String ||
        version.isEmpty ||
        database is! Map ||
        rawFiles is! List) {
      throw const FormatException('The update manifest has an invalid shape.');
    }
    final dbPath = database['path'];
    final dbHash = database['sha256'];
    final dbSize = database['size'];
    if (dbPath is! String ||
        dbHash is! String ||
        dbSize is! int ||
        dbSize < 0) {
      throw const FormatException('The manifest database entry is invalid.');
    }
    final files = [
      for (final item in rawFiles)
        ContentFile.fromJson((item as Map).cast<String, dynamic>()),
    ];
    if (files.map((file) => file.path).toSet().length != files.length) {
      throw const FormatException('The update manifest repeats a file path.');
    }
    return ContentManifest(
      version: version,
      databasePath: _safeRelative(dbPath),
      databaseSha256: _validateHash(dbHash),
      databaseSize: dbSize,
      files: files,
      databaseGzip: json['database_gzip'] is Map
          ? ContentFile.fromJson({
              ...(json['database_gzip'] as Map).cast<String, dynamic>(),
              // Not a media file, but the same safety checks apply.
              'url': (json['database_gzip'] as Map)['path'],
              'path': 'media/content.db.gz',
            })
          : null,
    );
  }

  final String version;
  final String databasePath;
  final String databaseSha256;
  final int databaseSize;
  final List<ContentFile> files;

  /// The same database compressed, when the server offers it. Its `url` is
  /// the download path; its `path` is unused.
  final ContentFile? databaseGzip;

  Map<String, dynamic> toJson() => {
    'format_version': 1,
    'version': version,
    'database': {
      'path': databasePath,
      'sha256': databaseSha256,
      'size': databaseSize,
    },
    if (databaseGzip case final gzip?)
      'database_gzip': {
        'path': gzip.url,
        'sha256': gzip.sha256,
        'size': gzip.size,
      },
    'files': [for (final file in files) file.toJson()],
  };

  int get totalBytes => files.fold(0, (sum, file) => sum + file.size);
}

class ContentFile {
  const ContentFile({
    required this.path,
    required this.url,
    required this.sha256,
    required this.size,
  });

  factory ContentFile.fromJson(Map<String, dynamic> json) {
    final path = json['path'];
    final url = json['url'];
    final hash = json['sha256'];
    final size = json['size'];
    if (path is! String ||
        url is! String ||
        hash is! String ||
        size is! int ||
        size < 0) {
      throw const FormatException('A media file entry is invalid.');
    }
    final safePath = _safeRelative(path);
    final safeUrl = _safeRelative(url);
    if (!(safePath.startsWith('media/') || safePath.startsWith('labs/'))) {
      throw const FormatException('Updates may only contain media and labs.');
    }
    if (!safeUrl.startsWith('files/')) {
      throw const FormatException('The manifest file URL is invalid.');
    }
    return ContentFile(
      path: safePath,
      url: safeUrl,
      sha256: _validateHash(hash),
      size: size,
    );
  }

  final String path;
  final String url;
  final String sha256;
  final int size;

  Map<String, dynamic> toJson() => {
    'path': path,
    'url': url,
    'sha256': sha256,
    'size': size,
  };
}

String _safeRelative(String value) {
  if (value.isEmpty || value.contains('\\') || value.startsWith('/')) {
    throw const FormatException('The update manifest contains an unsafe path.');
  }
  if (RegExp(r'[:<>|"?*\x00-\x1f]').hasMatch(value)) {
    throw const FormatException('The update manifest contains an unsafe path.');
  }
  final segments = value.split('/');
  if (segments.any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw const FormatException('The update manifest contains an unsafe path.');
  }
  return value;
}

String _validateHash(String value) {
  if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value)) {
    throw const FormatException(
      'The update manifest contains an invalid hash.',
    );
  }
  return value.toLowerCase();
}

/// Thrown by [ContentUpdateService.download] after [ContentUpdateService.pause].
/// Everything downloaded so far is kept for the next attempt.
class DownloadPaused implements Exception {
  const DownloadPaused();

  @override
  String toString() => 'The download is paused.';
}

/// The server's file size does not match the published content manifest.
class ContentIntegrityException implements Exception {
  const ContentIntegrityException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Downloads and verifies a release into a staging folder. A small startup
/// step installs it on the next launch, when the current SQLite file is closed.
class ContentUpdateService {
  ContentUpdateService({Uri? websiteUri, this.maxConcurrentDownloads = 3})
    : assert(maxConcurrentDownloads >= 1 && maxConcurrentDownloads <= 6),
      websiteUri = ContentServerSettings.validate(
        (websiteUri ?? Uri.parse(ContentServerSettings.defaultWebsiteUrl))
            .toString(),
      );

  final Uri websiteUri;
  final int maxConcurrentDownloads;
  Uri get apiBaseUri => ContentServerSettings.apiBase(websiteUri);
  HttpClient? _client;
  bool _paused = false;
  Completer<void>? _pauseSignal;

  /// How long to wait before retrying after the connection drops.
  static Duration Function(int failures) retryDelay = (failures) =>
      Duration(seconds: (5 * failures).clamp(5, 60));

  /// Replaced in tests, to trust a local test server.
  static HttpClient Function() createClient = HttpClient.new;

  /// Stops the download soon, keeping everything received so far.
  void pause() {
    _paused = true;
    if (_pauseSignal?.isCompleted == false) _pauseSignal!.complete();
    _client?.close(force: true);
    _client = null;
  }

  HttpClient get _http => _client ??= (createClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..maxConnectionsPerHost = maxConcurrentDownloads);

  Future<ContentManifest> check() async {
    final response = await _get(apiBaseUri.resolve('manifest.json'));
    final decoded = jsonDecode(await utf8.decodeStream(response));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The update manifest is not an object.');
    }
    return ContentManifest.fromJson(decoded);
  }

  Future<bool> isCurrent(ContentManifest latest) async {
    final current = await installedContent();
    if (current == null) return false;
    try {
      if (current.databaseSha256 != latest.databaseSha256 ||
          current.files.length != latest.files.length) {
        return false;
      }
      final byPath = {for (final file in current.files) file.path: file.sha256};
      return latest.files.every((file) => byPath[file.path] == file.sha256);
    } on Object {
      return false;
    }
  }

  /// Downloads all changed files. [onProgress] reports bytes received and the
  /// total to download. If the connection drops it waits and tries again, as
  /// often as it takes; [onRetry] says when. Throws [DownloadPaused] after
  /// [pause]. Every completed file is kept, so calling this again resumes.
  Future<void> download(
    ContentManifest manifest, {
    required void Function(int received, int total) onProgress,
    void Function(Object error, Duration wait)? onRetry,
  }) async {
    final support = await getApplicationSupportDirectory();
    await support.create(recursive: true);
    final lock = await File(
      p.join(support.path, 'content-download.lock'),
    ).open(mode: FileMode.append);
    try {
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        throw const ContentIntegrityException(
          'Another app window is downloading content. Continue in that window or close it first.',
        );
      }
      await _downloadLocked(manifest, onProgress: onProgress, onRetry: onRetry);
    } finally {
      await lock.close();
    }
  }

  Future<void> _downloadLocked(
    ContentManifest manifest, {
    required void Function(int received, int total) onProgress,
    void Function(Object error, Duration wait)? onRetry,
  }) async {
    _paused = false;
    _pauseSignal = Completer<void>();
    final support = await getApplicationSupportDirectory();
    final root = Directory(p.join(support.path, 'pending-content-update'));
    final stagingManifest = File(p.join(root.path, 'download-manifest.json'));
    final manifestJson = jsonEncode(manifest.toJson());
    await root.create(recursive: true);
    if (!stagingManifest.existsSync() ||
        await stagingManifest.readAsString() != manifestJson) {
      // A newer release than the one being downloaded. Files are checked
      // against the new fingerprints, so those already downloaded and still
      // current are kept; it can no longer be installed as it stands.
      final ready = File(p.join(root.path, 'update.ready'));
      if (ready.existsSync()) await ready.delete();
      await stagingManifest.writeAsString(manifestJson, flush: true);
    }

    final installed = await installedContent();
    final shipped = await shippedContent();

    final changedFiles = <ContentFile>[];
    for (final file in manifest.files) {
      if (!await _sameFile(installed, file, support.path) &&
          !await _shippedFile(shipped, file)) {
        changedFiles.add(file);
      }
    }
    final downloadedDatabase = File(p.join(support.path, 'content.db'));
    final installedDatabase = downloadedDatabase.existsSync()
        ? downloadedDatabase
        : shippedDatabaseFile();
    final stagedDatabase = File(p.join(root.path, 'content.db'));
    final dbChanged =
        installed?.databaseSha256 != manifest.databaseSha256 ||
        !installedDatabase.existsSync() ||
        await installedDatabase.length() != manifest.databaseSize;
    final gzip = manifest.databaseGzip;
    final dbDone =
        !dbChanged ||
        await _isVerified(
          stagedDatabase,
          manifest.databaseSha256,
          manifest.databaseSize,
        );

    final tasks = <(Uri, File, String, int)>[
      if (!dbDone && gzip != null)
        (
          _resolve(gzip.url),
          File(p.join(root.path, 'content.db.gz')),
          gzip.sha256,
          gzip.size,
        )
      else if (!dbDone)
        (
          _resolve(manifest.databasePath),
          stagedDatabase,
          manifest.databaseSha256,
          manifest.databaseSize,
        ),
      for (final file in changedFiles)
        (
          _resolve(file.url),
          File(p.joinAll([root.path, ...p.posix.split(file.path)])),
          file.sha256,
          file.size,
        ),
    ];
    final total = tasks.fold<int>(0, (sum, task) => sum + task.$4);
    var received = 0;
    final counts = List<int>.filled(tasks.length, 0);
    var nextTask = 0;
    final stopped = Completer<void>();
    (Object, StackTrace)? fatal;
    void progress(int index, int count) {
      received += count - counts[index];
      counts[index] = count;
      onProgress(received, total);
    }

    // Count what is already on disk from earlier attempts, so the progress
    // bar starts where the download stopped instead of climbing from zero
    // while those files are re-checked.
    for (final (index, (_, target, hash, size)) in tasks.indexed) {
      final partial = File('${target.path}.${hash.substring(0, 16)}.part');
      final have = target.existsSync() && target.lengthSync() == size
          ? size
          : partial.existsSync()
          ? partial.lengthSync().clamp(0, size)
          : 0;
      counts[index] = have;
      received += have;
    }
    onProgress(received, total);

    Future<void> worker() async {
      while (!stopped.isCompleted && !_paused && nextTask < tasks.length) {
        final index = nextTask++;
        final (uri, target, hash, size) = tasks[index];
        try {
          var failures = 0;
          while (true) {
            if (_paused || stopped.isCompleted) return;
            try {
              await _downloadFile(
                uri,
                target,
                hash,
                size,
                (count, _) => progress(index, count),
              );
              break;
            } on Object catch (error) {
              if (_paused || stopped.isCompleted) return;
              if (!_isNetworkProblem(error)) rethrow;
              failures++;
              final wait = retryDelay(failures);
              onRetry?.call(error, wait);
              await Future.any([
                Future<void>.delayed(wait),
                _pauseSignal!.future,
                stopped.future,
              ]);
            }
          }
          if (target.path == p.join(root.path, 'content.db.gz')) {
            await _gunzip(target, stagedDatabase);
            if (!await _isVerified(
              stagedDatabase,
              manifest.databaseSha256,
              manifest.databaseSize,
            )) {
              await target.delete();
              await stagedDatabase.delete();
              throw const FormatException(
                'The downloaded lesson database failed verification.',
              );
            }
            await target.delete();
          }
          progress(index, size);
        } on Object catch (error, stack) {
          if (!stopped.isCompleted && !_paused) {
            fatal = (error, stack);
            stopped.complete();
            _client?.close(force: true);
          }
          return;
        }
      }
    }

    try {
      await Future.wait(List.generate(maxConcurrentDownloads, (_) => worker()));
      if (fatal != null) Error.throwWithStackTrace(fatal!.$1, fatal!.$2);
      if (_paused) throw const DownloadPaused();
      if (dbChanged) await _checkSqliteHeader(stagedDatabase);
      await _removeStrays(root, manifest);
      await File(
        p.join(root.path, 'content-manifest.json'),
      ).writeAsString(jsonEncode(manifest.toJson()), flush: true);
      await File(p.join(root.path, 'update.ready')).writeAsString('ready');
    } finally {
      close();
    }
  }

  /// Dropped connections and server hiccups are worth retrying; a file that
  /// fails its fingerprint check twice is not.
  static bool _isNetworkProblem(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException) {
      return true;
    }
    if (error is HttpException) {
      final status = RegExp(
        r'Server returned HTTP (\d{3})',
      ).firstMatch(error.message);
      if (status != null) {
        final code = int.parse(status[1]!);
        return code == 408 || code == 429 || code >= 500;
      }
      return true;
    }
    return error is FormatException && error.message.contains('incomplete');
  }

  Future<void> _gunzip(File source, File target) async {
    final temporary = File('${target.path}.unpacking');
    await source.openRead().transform(gzip.decoder).pipe(temporary.openWrite());
    if (target.existsSync()) await target.delete();
    await temporary.rename(target.path);
  }

  Future<void> _checkSqliteHeader(File database) async {
    final file = await database.open();
    try {
      final header = await file.read(16);
      if (ascii.decode(header, allowInvalid: true) != 'SQLite format 3\u0000') {
        throw const FormatException(
          'The downloaded lesson database is invalid.',
        );
      }
    } finally {
      await file.close();
    }
  }

  /// Files left from an earlier release that the current one doesn't have.
  Future<void> _removeStrays(Directory root, ContentManifest manifest) async {
    final wanted = {
      for (final file in manifest.files)
        p.normalize(p.joinAll([root.path, ...p.posix.split(file.path)])),
    };
    for (final area in ['media', 'labs']) {
      final dir = Directory(p.join(root.path, area));
      if (!dir.existsSync()) continue;
      await for (final entity in dir.list(recursive: true)) {
        if (entity is File && !wanted.contains(p.normalize(entity.path))) {
          await entity.delete();
        }
      }
    }
  }

  /// The installer's copy of [next], when it is the same file. Trusted when
  /// the installer's own manifest lists it; otherwise checked.
  Future<bool> _shippedFile(ContentManifest? shipped, ContentFile next) async {
    final local = File(p.joinAll([_appFolder, ...p.posix.split(next.path)]));
    if (!local.existsSync() || await local.length() != next.size) return false;
    final listed =
        shipped?.files.any(
          (old) => old.path == next.path && old.sha256 == next.sha256,
        ) ??
        false;
    return listed || await _isVerified(local, next.sha256, next.size);
  }

  Future<bool> _sameFile(
    ContentManifest? installed,
    ContentFile next,
    String supportPath,
  ) async {
    final local = File(p.joinAll([supportPath, ...p.posix.split(next.path)]));
    if (!local.existsSync() || await local.length() != next.size) return false;

    final wasInstalled = installed?.files.any(
      (old) =>
          old.path == next.path &&
          old.sha256 == next.sha256 &&
          old.size == next.size,
    );
    if (wasInstalled == true) return true;

    // A previous online release may have unpublished this file. Keep its
    // cached bytes and reuse them if a later release publishes the same file.
    return _isVerified(local, next.sha256, next.size);
  }

  Uri _resolve(String path) {
    final uri = apiBaseUri.resolve(path);
    if (uri.scheme != 'https' ||
        uri.host != apiBaseUri.host ||
        uri.port != apiBaseUri.port) {
      throw const FormatException('The update file URL is outside its server.');
    }
    return uri;
  }

  Future<HttpClientResponse> _get(Uri uri) async {
    final request = await _http.getUrl(uri);
    request.headers.set(
      HttpHeaders.cacheControlHeader,
      'no-cache, no-transform',
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException(
        'Server returned HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    return response;
  }

  Future<HttpClientResponse> _downloadResponse(Uri uri, int offset) async {
    final request = await _http.getUrl(uri);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
    request.headers.set(
      HttpHeaders.cacheControlHeader,
      'no-cache, no-transform',
    );
    if (offset > 0) {
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
    }
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent &&
        !(offset > 0 &&
            response.statusCode == HttpStatus.requestedRangeNotSatisfiable)) {
      final status = response.statusCode;
      await response.drain<void>();
      throw HttpException('Server returned HTTP $status', uri: uri);
    }
    if (offset > 0 && response.statusCode == HttpStatus.partialContent) {
      final contentRange = response.headers.value(
        HttpHeaders.contentRangeHeader,
      );
      if (contentRange == null || !contentRange.startsWith('bytes $offset-')) {
        await response.drain<void>();
        throw const ContentIntegrityException(
          'The server returned an invalid resume range.',
        );
      }
    }
    return response;
  }

  Future<void> _downloadFile(
    Uri uri,
    File target,
    String expectedHash,
    int? expectedSize,
    void Function(int received, int total) onProgress,
  ) async {
    try {
      await _downloadFileAttempt(
        uri,
        target,
        expectedHash,
        expectedSize,
        onProgress,
      );
      return;
    } on Object catch (error) {
      if (_paused ||
          !(error is ContentIntegrityException ||
              (error is FormatException &&
                  error.message.contains('failed verification')))) {
        rethrow;
      }
      // Discard only this damaged partial. Keep all verified downloads.
      final partial = File(
        '${target.path}.${expectedHash.substring(0, 16)}.part',
      );
      await _deleteIfPresent(partial);
      var fresh = uri;
      final relative = uri.path.substring(apiBaseUri.path.length);
      final match = RegExp(r'^files/([^/]+)/(.+)$').firstMatch(relative);
      if (match != null && !match[2]!.startsWith('raw/')) {
        final token = utf8
            .encode(match[2]!)
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        fresh = apiBaseUri.resolve('files/${match[1]}/raw/$token');
      }
      fresh = fresh.replace(
        queryParameters: {
          ...fresh.queryParameters,
          'offline_retry': DateTime.now().microsecondsSinceEpoch.toString(),
        },
      );
      try {
        // One clean attempt through binary transport; never accept altered bytes.
        await _downloadFileAttempt(
          fresh,
          target,
          expectedHash,
          expectedSize,
          onProgress,
        );
      } on HttpException catch (retryError) {
        if (retryError.message.contains('HTTP 404')) throw error;
        rethrow;
      }
    }
  }

  Future<void> _downloadFileAttempt(
    Uri uri,
    File target,
    String expectedHash,
    int? expectedSize,
    void Function(int received, int total) onProgress,
  ) async {
    await target.parent.create(recursive: true);
    final temporary = File(
      '${target.path}.${expectedHash.substring(0, 16)}.part',
    );
    if (await _isVerified(target, expectedHash, expectedSize ?? -1)) {
      onProgress(expectedSize ?? 0, expectedSize ?? 0);
      return;
    }
    if (target.existsSync()) await target.delete();
    final hasTemporary = temporary.existsSync();
    var offset = hasTemporary ? await temporary.length() : 0;
    if (hasTemporary && expectedSize != null && offset >= expectedSize) {
      if (await _isVerified(temporary, expectedHash, expectedSize)) {
        await temporary.rename(target.path);
        onProgress(expectedSize, expectedSize);
        return;
      }
      await _deleteIfPresent(temporary);
      offset = 0;
    }

    var response = await _downloadResponse(uri, offset);
    if (offset > 0 &&
        response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      final actualSize = _rangeTotalSize(
        response.headers.value(HttpHeaders.contentRangeHeader),
      );
      if (actualSize != null && actualSize != expectedSize) {
        await response.drain<void>();
        throw ContentIntegrityException(
          'The server file is $actualSize bytes, but its manifest expects '
          '$expectedSize bytes. The download does not match the published file. '
          'Resume to check the latest download links.',
        );
      }
      // The server's current file is shorter or has changed since this partial
      // was saved. Discard just this partial and make one fresh request.
      await response.drain<void>();
      await _deleteIfPresent(temporary);
      offset = 0;
      response = await _downloadResponse(uri, 0);
    }
    if (offset > 0 && response.statusCode == HttpStatus.partialContent) {
      final actualSize = _rangeTotalSize(
        response.headers.value(HttpHeaders.contentRangeHeader),
      );
      if (actualSize != null && actualSize != expectedSize) {
        await response.drain<void>();
        throw ContentIntegrityException(
          'The server file is $actualSize bytes, but its manifest expects '
          '$expectedSize bytes. The download does not match the published file. '
          'Resume to check the latest download links.',
        );
      }
    }
    // Some servers ignore Range. In that case safely restart this file only.
    if (offset > 0 && response.statusCode == HttpStatus.ok) {
      // This is already a complete response from byte zero; consume it rather
      // than discarding it and issuing a second large request.
      offset = 0;
    }
    if (offset == 0 && response.statusCode == HttpStatus.partialContent) {
      await response.drain<void>();
      throw const ContentIntegrityException(
        'Server returned a partial file without a resume request.',
      );
    }
    onProgress(offset, expectedSize ?? response.contentLength);
    final output = temporary.openWrite(
      mode: offset > 0 ? FileMode.append : FileMode.write,
    );
    var received = offset;
    try {
      await for (final chunk in response.timeout(const Duration(minutes: 1))) {
        received += chunk.length;
        output.add(chunk);
        onProgress(received, expectedSize ?? response.contentLength);
      }
      await output.flush();
      await output.close();
      if (expectedSize != null && received != expectedSize) {
        await _deleteIfPresent(temporary);
        throw ContentIntegrityException(
          'The server sent $received bytes, but its manifest expects '
          '$expectedSize bytes. The download does not match the published file. '
          'Resume to check the latest download links.',
        );
      }
      if (!await _isVerified(
        temporary,
        expectedHash,
        expectedSize ?? received,
      )) {
        await _deleteIfPresent(temporary);
        throw const FormatException(
          'A downloaded content file failed verification.',
        );
      }
      if (target.existsSync()) await target.delete();
      await temporary.rename(target.path);
    } on Object {
      await output.close();
      // Keep partial bytes after network errors so the next attempt can resume.
      rethrow;
    }
  }

  Future<bool> _isVerified(File file, String hash, int size) async {
    if (!file.existsSync() || await file.length() != size) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == hash;
  }

  /// A partial may already have been removed by the failed download attempt or
  /// by another cleanup task. Ignore only that missing-file race; preserve
  /// permission and other filesystem errors.
  Future<void> _deleteIfPresent(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      if (await file.exists()) rethrow;
    }
  }

  int? _rangeTotalSize(String? contentRange) {
    if (contentRange == null) return null;
    final match = RegExp(
      r'^bytes (?:\d+-\d+|\*)/(\d+)$',
    ).firstMatch(contentRange);
    return match == null ? null : int.tryParse(match[1]!);
  }

  void close() {
    // Disposing the screen must also wake retry waits and release its cache lock.
    pause();
  }
}

/// The folder the app is installed in. Tests point it elsewhere.
String Function() appFolderLocator = () =>
    p.dirname(Platform.resolvedExecutable);

String get _appFolder => appFolderLocator();

/// The content database the installer put beside the app.
File shippedDatabaseFile() => File(
  p.joinAll([
    _appFolder,
    'data',
    'flutter_assets',
    'assets',
    'sqlite_db_files',
    'sqlLiteElearning.db',
  ]),
);

Future<ContentManifest?> _readManifest(File file) async {
  if (!file.existsSync()) return null;
  try {
    // Tolerate a byte-order mark, which Windows tools like to add.
    final text = (await file.readAsString()).replaceFirst('\uFEFF', '');
    final json = jsonDecode(text);
    return json is Map<String, dynamic> ? ContentManifest.fromJson(json) : null;
  } on Object {
    return null;
  }
}

/// What the installer contains, if it was built with
/// tool/build_offline_package.ps1.
Future<ContentManifest?> shippedContent() =>
    _readManifest(File(p.join(_appFolder, 'content-manifest.json')));

/// The content the app is using now: the last downloaded update, or else
/// what the installer shipped.
Future<ContentManifest?> installedContent() async {
  final support = await getApplicationSupportDirectory();
  return await _readManifest(
        File(p.join(support.path, 'content-manifest.json')),
      ) ??
      await shippedContent();
}

/// After a newer installer is installed over a computer that had downloaded
/// updates, the installer's content must win. Downloaded pictures and videos
/// stay cached, and are reused when a later update needs the same files.
Future<void> preferNewInstallerContent() async {
  final shipped = await shippedContent();
  if (shipped == null) return; // a developer build
  final support = await getApplicationSupportDirectory();
  final marker = File(p.join(support.path, 'installer-content-version'));
  final seen = marker.existsSync() ? await marker.readAsString() : null;
  if (seen == shipped.version) return;
  final downloaded = await _readManifest(
    File(p.join(support.path, 'content-manifest.json')),
  );
  if (downloaded != null && downloaded.version != shipped.version) {
    for (final name in ['content.db', 'content-manifest.json']) {
      final file = File(p.join(support.path, name));
      if (file.existsSync()) await file.delete();
    }
    // The downloaded lab list would otherwise hide the installer's.
    final labs = File(p.join(support.path, 'labs', 'labs.json'));
    if (labs.existsSync()) await labs.delete();
  }
  await support.create(recursive: true);
  await marker.writeAsString(shipped.version);
}

/// Activates a complete downloaded update before opening SQLite or looking up
/// media. The current learner database is never touched.
Future<void> activatePendingContentUpdate() async {
  final support = await getApplicationSupportDirectory();
  final root = Directory(p.join(support.path, 'pending-content-update'));
  if (!File(p.join(root.path, 'update.ready')).existsSync()) return;

  final stagedDatabase = File(p.join(root.path, 'content.db'));
  if (stagedDatabase.existsSync()) {
    final target = File(p.join(support.path, 'content.db'));
    final backup = File('${target.path}.previous');
    if (backup.existsSync()) await backup.delete();
    if (target.existsSync()) await target.rename(backup.path);
    try {
      await stagedDatabase.rename(target.path);
      if (backup.existsSync()) await backup.delete();
    } on Object {
      if (!target.existsSync() && backup.existsSync()) {
        await backup.rename(target.path);
      }
      rethrow;
    }
  }

  for (final area in ['media', 'labs']) {
    final staged = Directory(p.join(root.path, area));
    if (!staged.existsSync()) continue;
    await for (final entity in staged.list(recursive: true)) {
      if (entity is! File) continue;
      final relative = p.relative(entity.path, from: staged.path);
      final destination = File(p.join(support.path, area, relative));
      await destination.parent.create(recursive: true);
      if (entity.path.endsWith('.part')) continue; // never finished
      if (destination.existsSync()) await destination.delete();
      try {
        // Same drive: instant, and needs no extra space.
        await entity.rename(destination.path);
      } on FileSystemException {
        final temporary = File('${destination.path}.update');
        await entity.copy(temporary.path);
        await temporary.rename(destination.path);
      }
    }
  }

  final manifest = File(p.join(root.path, 'content-manifest.json'));
  if (manifest.existsSync()) {
    await manifest.copy(p.join(support.path, 'content-manifest.json'));
  }
  await root.delete(recursive: true);
}
