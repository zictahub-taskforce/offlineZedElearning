import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '/data/content_updates.dart';

/// Looks for new content on the website in the background: shortly after the
/// app opens, then every hour. Without internet it stays quiet and tries again
/// at the next check.
class UpdateChecker extends ChangeNotifier {
  UpdateChecker({
    this.firstCheck = const Duration(seconds: 20),
    this.interval = const Duration(hours: 1),
  });

  final Duration firstCheck;
  final Duration interval;
  Timer? _timer;
  bool _checking = false;

  /// A newer release on the website than the content in use.
  ContentManifest? available;

  /// An update has been downloaded and installs when the app reopens.
  bool readyToInstall = false;

  /// True once the banner has been closed, until something new turns up.
  bool dismissed = false;

  bool get showBanner => !dismissed && (available != null || readyToInstall);

  void start() {
    _timer?.cancel();
    _timer = Timer(firstCheck, () async {
      await checkNow();
      _timer = Timer.periodic(interval, (_) => checkNow());
    });
  }

  /// Checks now. Safe to call at any time; overlapping calls are ignored.
  Future<void> checkNow() async {
    if (_checking) return;
    _checking = true;
    try {
      final support = await getApplicationSupportDirectory();
      final ready = File(
        p.join(support.path, 'pending-content-update', 'update.ready'),
      ).existsSync();
      final service = ContentUpdateService(
        websiteUri: await ContentServerSettings.load(),
      );
      ContentManifest? newer;
      try {
        final latest = await service.check();
        if (!await service.isCurrent(latest) &&
            !await _alreadyDownloaded(support, latest)) {
          newer = latest;
        }
      } finally {
        service.close();
      }
      _update(newer, ready);
    } on Object catch (error) {
      // Offline, or the website is down: nothing to tell the learner.
      debugPrint('Update check: $error');
    } finally {
      _checking = false;
    }
  }

  /// The release waiting to install is already the latest one.
  Future<bool> _alreadyDownloaded(
    Directory support,
    ContentManifest latest,
  ) async {
    final staged = p.join(support.path, 'pending-content-update');
    if (!File(p.join(staged, 'update.ready')).existsSync()) return false;
    final file = File(p.join(staged, 'content-manifest.json'));
    if (!file.existsSync()) return false;
    return (await file.readAsString()).contains(
      '"version":"${latest.version}"',
    );
  }

  void _update(ContentManifest? newer, bool ready) {
    final changed =
        newer?.version != available?.version || ready != readyToInstall;
    available = newer;
    readyToInstall = ready;
    if (changed) dismissed = false; // something new: show it again
    if (changed) notifyListeners();
  }

  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
