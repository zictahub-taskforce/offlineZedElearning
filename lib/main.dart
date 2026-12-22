import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:window_manager/window_manager.dart';

import '/data/content_repository.dart';
import '/data/content_updates.dart';
import '/data/error_log.dart';
import '/data/labs.dart';
import '/data/learner_store.dart';
import '/data/local_media.dart';
import '/state/session.dart';
import '/state/update_checker.dart';
import '/widgets/common.dart';
import 'router.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ErrorLog.start();
  await _openWindow();
  try {
    await preferNewInstallerContent();
    await activatePendingContentUpdate();
    final session = await _loadSession();
    runApp(OfflineApp(session, labs: await _loadLabs()));
  } on Object catch (e, stack) {
    // Say what went wrong rather than leaving a blank window.
    debugPrint('$e\n$stack');
    ErrorLog.write('Could not open', e, stack);
    runApp(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: EmptyState(
            image: 'error',
            title: 'zedElearning could not open its lessons',
            message: 'Try installing the app again.\n\n$e',
          ),
        ),
      ),
    );
  }
}

Future<void> _openWindow() async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    title: 'zedElearning Offline',
    size: Size(1280, 720),
    // Small enough for a 1366x768 school laptop.
    minimumSize: Size(760, 560),
    center: true,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
}

Future<Session> _loadSession() async {
  sqfliteFfiInit();
  await LocalMedia.initialize();
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);
  return Session.load(
    await ContentRepository.open(await _contentPath(support)),
    await LearnerStore.open(p.join(support.path, 'learners.db')),
  );
}

Future<LabLibrary> _loadLabs() async {
  final support = await getApplicationSupportDirectory();
  if (Platform.isWindows) {
    // The browser engine keeps its cache here; the install folder may be
    // read-only.
    await WebviewController.initializeEnvironment(
      userDataPath: p.join(support.path, 'webview'),
    );
  }
  return LabLibrary.load(extraRoot: p.join(support.path, 'labs'));
}

/// Desktop builds keep assets as ordinary files, so the content is opened where
/// it was installed: no copy to go stale when the app is updated.
Future<String> _contentPath(Directory support) async {
  const asset = 'assets/sqlite_db_files/sqlLiteElearning.db';
  final updated = File(p.join(support.path, 'content.db'));
  if (updated.existsSync()) return updated.path;
  final installed = File(
    p.joinAll([
      p.dirname(Platform.resolvedExecutable),
      'data',
      'flutter_assets',
      ...p.posix.split(asset),
    ]),
  );
  if (installed.existsSync()) return installed.path;

  final copy = File(p.join(support.path, 'content.db'));
  final data = await rootBundle.load(asset);
  if (!copy.existsSync() || copy.lengthSync() != data.lengthInBytes) {
    await copy.writeAsBytes(Uint8List.sublistView(data), flush: true);
  }
  return copy.path;
}

class OfflineApp extends StatefulWidget {
  const OfflineApp(this.session, {super.key, this.labs, this.updates});

  final Session session;
  final LabLibrary? labs;

  /// Given in tests; otherwise the app checks the website itself.
  final UpdateChecker? updates;

  @override
  State<OfflineApp> createState() => _OfflineAppState();
}

class _OfflineAppState extends State<OfflineApp> {
  late final _router = buildRouter(widget.session);
  late final _updates = widget.updates ?? (UpdateChecker()..start());

  @override
  void dispose() {
    _router.dispose();
    if (widget.updates == null) _updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: widget.session),
      Provider.value(value: widget.labs ?? LabLibrary.none()),
      ChangeNotifierProvider.value(value: _updates),
    ],
    child: MaterialApp.router(
      title: 'zedElearning Offline',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: _router,
    ),
  );
}
