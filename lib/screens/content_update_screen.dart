import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '/data/content_updates.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Downloads the latest published content bundle without touching learner data.
class ContentUpdateScreen extends StatefulWidget {
  const ContentUpdateScreen({super.key});

  @override
  State<ContentUpdateScreen> createState() => _ContentUpdateScreenState();
}

class _ContentUpdateScreenState extends State<ContentUpdateScreen> {
  ContentUpdateService? _service;
  ContentManifest? _manifest;
  bool? _current;
  bool _checking = true;
  bool _downloading = false;
  bool _ready = false;
  bool _building = false;
  bool _buildDone = false;
  String? _error;
  int _received = 0;
  int _total = 0;
  String? _projectRoot;
  String _buildLog = '';

  @override
  void initState() {
    super.initState();
    _projectRoot = _findProjectRoot();
    unawaited(_initializeService());
  }

  Future<void> _initializeService() async {
    final baseUri = await ContentServerSettings.load();
    if (!mounted) return;
    _service = ContentUpdateService(baseUri: baseUri);
    await _check();
  }

  @override
  void dispose() {
    _service?.close();
    super.dispose();
  }

  Future<void> _check() async {
    final service = _service;
    if (service == null) return;
    setState(() {
      _checking = true;
      _error = null;
      _manifest = null;
      _current = null;
      _ready = false;
    });
    try {
      final manifest = await service.check();
      final current = await service.isCurrent(manifest);
      if (!mounted) return;
      setState(() {
        _manifest = manifest;
        _current = current;
        _checking = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _checking = false;
      });
    }
  }

  Future<void> _download() async {
    final service = _service;
    final manifest = _manifest;
    if (service == null || manifest == null) return;
    setState(() {
      _downloading = true;
      _error = null;
      _received = 0;
      _total = manifest.totalBytes + manifest.databaseSize;
    });
    try {
      await service.download(
        manifest,
        onProgress: (received, total) {
          if (!mounted) return;
          if (received - _received < 1024 * 1024 && received < total) return;
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _ready = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _closeToApply() async {
    // Startup installs the staged database before SQLite opens it.
    await windowManager.close();
  }

  String? _findProjectRoot() {
    if (!Platform.isWindows) return null;
    var directory = Directory(p.dirname(Platform.resolvedExecutable));
    while (true) {
      final candidate = File(
        p.join(directory.path, 'tool', 'build_offline_package.ps1'),
      );
      if (File(p.join(directory.path, 'pubspec.yaml')).existsSync() &&
          candidate.existsSync()) {
        return directory.path;
      }
      final parent = directory.parent;
      if (parent.path == directory.path) return null;
      directory = parent;
    }
  }

  Future<void> _buildInstaller() async {
    final projectRoot = _projectRoot;
    final service = _service;
    if (projectRoot == null || service == null || _building) return;
    setState(() {
      _building = true;
      _buildDone = false;
      _buildLog = '';
      _error = null;
    });
    try {
      final script = p.join(projectRoot, 'tool', 'build_offline_package.ps1');
      final process = await Process.start('powershell.exe', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script,
        '-ManifestUrl',
        service.baseUri.resolve('manifest.json').toString(),
      ], workingDirectory: projectRoot);
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendBuildLog);
      process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_appendBuildLog);
      final code = await process.exitCode;
      if (!mounted) return;
      setState(() {
        _building = false;
        _buildDone = code == 0;
        if (code != 0) {
          _error =
              'Installer build failed (exit code $code). See the build window for details.';
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _building = false;
        _error = 'Could not start the installer build: $error';
      });
    }
  }

  void _appendBuildLog(String line) {
    if (!mounted) return;
    setState(() {
      final lines = [
        ..._buildLog.split('\n').where((line) => line.isNotEmpty),
        line,
      ];
      _buildLog = lines
          .skip(lines.length > 4 ? lines.length - 4 : 0)
          .join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    final manifest = _manifest;
    final text = Theme.of(context).textTheme;
    return PageBody(
      maxWidth: 760,
      children: [
        Text('Update lessons', style: text.displaySmall),
        const SizedBox(height: 6),
        const Text(
          'Connect to the internet to download the latest lessons, pictures, '
          'videos and virtual labs. If the connection drops, reconnect and resume; '
          'downloaded portions are kept. Learner progress and results stay on this computer.',
          style: TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 24),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_checking) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 16),
                const Text('Checking for published content updates…'),
              ] else if (_error != null) ...[
                Text(
                  _manifest == null
                      ? 'Could not check for updates'
                      : 'Download interrupted',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  _error!,
                  style: const TextStyle(color: Brand.muted),
                ),
                if (_manifest != null) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Your partial download is saved on this computer. Reconnect to the internet and resume it.',
                    style: TextStyle(color: Brand.muted),
                  ),
                ],
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _downloading
                      ? null
                      : (_manifest == null ? _check : _download),
                  icon: Icon(
                    _manifest == null ? Icons.refresh : Icons.download,
                  ),
                  label: Text(
                    _manifest == null ? 'Check again' : 'Resume download',
                  ),
                ),
              ] else if (_ready) ...[
                const Icon(
                  Icons.check_circle_outline,
                  color: Brand.green,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text('Update downloaded', style: text.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Close and reopen zedElearning to finish installing it. '
                  'Your saved progress and scores will be kept.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _closeToApply,
                  icon: const Icon(Icons.close),
                  label: const Text('Close app'),
                ),
              ] else if (_current == true) ...[
                const Icon(
                  Icons.cloud_done_outlined,
                  color: Brand.green,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text('You have the latest content', style: text.titleLarge),
                const SizedBox(height: 8),
                Text(
                  'Version ${manifest?.version ?? ''} is already installed.',
                  style: const TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _check,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Check again'),
                ),
              ] else if (_downloading) ...[
                Text('Downloading content', style: text.titleLarge),
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: _total > 0
                      ? (_received / _total).clamp(0.0, 1.0)
                      : null,
                ),
                const SizedBox(height: 8),
                Text(
                  '${_formatBytes(_received)} of ${_formatBytes(_total)}',
                  style: const TextStyle(color: Brand.muted),
                ),
              ] else ...[
                Text('New content is available', style: text.titleLarge),
                const SizedBox(height: 8),
                Text(
                  'Version ${manifest?.version ?? ''} · '
                  '${manifest?.files.length ?? 0} media and lab files · '
                  '${_formatBytes(manifest == null ? 0 : manifest.totalBytes + manifest.databaseSize)}',
                  style: const TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _download,
                  icon: const Icon(Icons.download),
                  label: const Text('Download update'),
                ),
              ],
              if (_downloading && _error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              if (_projectRoot != null) ...[
                const Divider(height: 32),
                Text('Build a USB installer', style: text.titleMedium),
                const SizedBox(height: 6),
                const Text(
                  'Downloads a verified content snapshot, builds the Windows '
                  'app and creates a setup EXE. This developer computer needs '
                  'Flutter and Inno Setup 6 installed.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _building || _downloading ? null : _buildInstaller,
                  icon: _building
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.inventory_2_outlined),
                  label: Text(
                    _building ? 'Building installer…' : 'Build installer EXE',
                  ),
                ),
                if (_buildDone) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Installer created in the project’s dist folder.',
                    style: TextStyle(color: Brand.muted),
                  ),
                ],
                if (_buildLog.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    _buildLog,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
