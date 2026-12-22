import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/data/content_updates.dart';

enum UpdateStatus {
  /// Not checked yet, or the website couldn't be reached.
  unknown,

  /// The content in use is the website's latest.
  upToDate,

  /// The website has newer content.
  available,
  downloading,

  /// Stopped by the learner. Picks up where it stopped.
  paused,

  /// Downloaded; installs when the app reopens.
  readyToInstall,

  /// Something other than the connection went wrong, such as a file that
  /// failed its fingerprint check.
  failed,
}

/// Keeps the content up to date for the whole app, on every page:
///
/// - checks the website shortly after the app opens and every hour;
/// - runs the download, which carries on while the learner uses the app, so
///   leaving the Update page doesn't stop it;
/// - if the app closes mid-download (or the computer is switched off), carries
///   on by itself the next time the app opens online. Only Pause stops that.
class UpdateChecker extends ChangeNotifier {
  UpdateChecker({
    this.firstCheck = const Duration(seconds: 20),
    this.interval = const Duration(hours: 1),
  });

  final Duration firstCheck;
  final Duration interval;

  /// Remembers that a download should carry on, across restarts.
  static const _wantedKey = 'content_download_wanted';

  Timer? _timer;
  bool _checking = false;
  bool _pauseRequested = false;
  ContentUpdateService? _service;

  UpdateStatus status = UpdateStatus.unknown;

  /// The website's latest content, once checked.
  ContentManifest? latest;

  /// Bytes received and bytes to download, while downloading or paused.
  int received = 0;
  int total = 0;

  /// Shown while waiting to retry after the connection dropped.
  String? retrying;

  /// Why the download stopped, when [status] is [UpdateStatus.failed].
  String? error;

  /// The last check could not reach the website.
  bool offline = false;

  /// True once the banner has been closed, until something new turns up.
  bool dismissed = false;

  bool get checking => _checking;

  /// A newer release on the website than the content in use.
  ContentManifest? get available =>
      status == UpdateStatus.available ||
          status == UpdateStatus.downloading ||
          status == UpdateStatus.paused ||
          status == UpdateStatus.failed
      ? latest
      : null;

  bool get readyToInstall => status == UpdateStatus.readyToInstall;

  bool get showBanner =>
      !dismissed &&
      status != UpdateStatus.unknown &&
      status != UpdateStatus.upToDate;

  double? get fraction => total > 0 ? (received / total).clamp(0.0, 1.0) : null;

  void start() {
    _timer?.cancel();
    _timer = Timer(firstCheck, () async {
      await checkNow();
      if (await _wanted()) unawaited(download());
      _timer = Timer.periodic(interval, (_) => checkNow());
    });
  }

  /// Checks the website now. Does nothing while a download is running: that
  /// download already fetches the latest version.
  Future<void> checkNow() async {
    if (_checking || status == UpdateStatus.downloading) return;
    _checking = true;
    notifyListeners();
    try {
      final service = ContentUpdateService(
        websiteUri: await ContentServerSettings.load(),
      );
      try {
        final found = await service.check();
        final next = await service.isCurrent(found)
            ? UpdateStatus.upToDate
            : await _alreadyDownloaded(found)
            ? UpdateStatus.readyToInstall
            : status == UpdateStatus.paused && latest?.version == found.version
            ? UpdateStatus.paused
            : UpdateStatus.available;
        if (next != status || found.version != latest?.version) {
          dismissed = false; // something new: show it again
        }
        latest = found;
        status = next;
        offline = false;
      } finally {
        service.close();
      }
    } on Object catch (e) {
      // Offline, or the website is down: nothing to tell the learner.
      debugPrint('Update check: $e');
      offline = true;
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  /// Downloads the latest content in the background. Safe to call again:
  /// a second call while downloading does nothing, and after a pause, a cut
  /// or a restart it carries on from what is already on disk.
  Future<void> download() async {
    if (status == UpdateStatus.downloading) return;
    _pauseRequested = false;
    status = UpdateStatus.downloading;
    error = null;
    retrying = null;
    dismissed = false;
    notifyListeners();
    await _setWanted(true);

    final service = _service = ContentUpdateService(
      websiteUri: await ContentServerSettings.load(),
    );
    var lastNotified = 0;
    try {
      // Always against the newest release, which may have changed since the
      // last check. Files from an older release that still match are kept.
      final found = await _checkUntilOnline(service);
      if (found == null || _pauseRequested) {
        throw const DownloadPaused(); // paused before any file started
      }
      latest = found;
      await service.download(
        found,
        onProgress: (bytes, of) {
          received = bytes;
          total = of;
          // A notification per megabyte is plenty for a progress bar.
          if (retrying != null ||
              bytes - lastNotified >= 1 << 20 ||
              bytes >= of) {
            retrying = null;
            lastNotified = bytes;
            notifyListeners();
          }
        },
        onRetry: (e, wait) {
          retrying =
              'The connection dropped. Trying again in ${wait.inSeconds} '
              'seconds. Nothing downloaded so far is lost.';
          notifyListeners();
        },
      );
      status = UpdateStatus.readyToInstall;
      await _setWanted(false);
    } on DownloadPaused {
      status = UpdateStatus.paused;
      // Pause may have landed while the "carry on" flag was being saved.
      await _setWanted(false);
    } on Object catch (e) {
      status = UpdateStatus.failed;
      error = e.toString();
    } finally {
      if (identical(_service, service)) _service = null;
      service.close();
      retrying = null;
      notifyListeners();
    }
  }

  /// Waits for the website, trying again as the connection comes back.
  Future<ContentManifest?> _checkUntilOnline(
    ContentUpdateService service,
  ) async {
    for (var failures = 1; ; failures++) {
      if (_pauseRequested) return null;
      try {
        final found = await service.check();
        offline = false;
        return found;
      } on Object catch (e) {
        if (_pauseRequested) return null;
        offline = true;
        final wait = ContentUpdateService.retryDelay(failures);
        retrying =
            'Waiting for the internet. Trying again in ${wait.inSeconds} '
            'seconds. Nothing downloaded so far is lost.';
        notifyListeners();
        debugPrint('Update download waiting: $e');
        await Future<void>.delayed(wait);
      }
    }
  }

  /// Stops the download, keeping everything received. It stays stopped,
  /// even after a restart, until Continue is pressed.
  Future<void> pause() async {
    _pauseRequested = true;
    _service?.pause(); // the download then reports itself paused
    await _setWanted(false);
  }

  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  /// The release waiting to install is already [found].
  Future<bool> _alreadyDownloaded(ContentManifest found) async {
    final support = await getApplicationSupportDirectory();
    final staged = p.join(support.path, 'pending-content-update');
    if (!File(p.join(staged, 'update.ready')).existsSync()) return false;
    final file = File(p.join(staged, 'content-manifest.json'));
    if (!file.existsSync()) return false;
    return (await file.readAsString()).contains('"version":"${found.version}"');
  }

  Future<bool> _wanted() async =>
      (await SharedPreferences.getInstance()).getBool(_wantedKey) ?? false;

  Future<void> _setWanted(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    value
        ? await prefs.setBool(_wantedKey, true)
        : await prefs.remove(_wantedKey);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _service?.pause();
    super.dispose();
  }
}
