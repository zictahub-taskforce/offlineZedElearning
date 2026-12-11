import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';

import '/data/content_repository.dart';
import '/data/learner_store.dart';
import '/data/local_media.dart';
import '/state/session.dart';
import '/widgets/common.dart';
import 'router.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _openWindow();
  try {
    runApp(OfflineApp(await _loadSession()));
  } on Object catch (e, stack) {
    // Say what went wrong rather than leaving a blank window.
    debugPrint('$e\n$stack');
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

/// Desktop builds keep assets as ordinary files, so the content is opened where
/// it was installed: no copy to go stale when the app is updated.
Future<String> _contentPath(Directory support) async {
  const asset = 'assets/sqlite_db_files/sqlLiteElearning.db';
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
  const OfflineApp(this.session, {super.key});

  final Session session;

  @override
  State<OfflineApp> createState() => _OfflineAppState();
}

class _OfflineAppState extends State<OfflineApp> {
  late final _router = buildRouter(widget.session);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: widget.session,
    child: MaterialApp.router(
      title: 'zedElearning Offline',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: _router,
    ),
  );
}
