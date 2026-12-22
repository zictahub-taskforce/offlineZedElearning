import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:window_manager/window_manager.dart';

import 'package:provider/provider.dart';

import '/data/content_updates.dart';
import '/state/update_checker.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Downloads the latest published content bundle without touching learner data.
class ContentUpdateScreen extends StatefulWidget {
  const ContentUpdateScreen({super.key, this.autoDownload = false});

  final bool autoDownload;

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
  bool _paused = false;
  String? _error;

  /// Shown while waiting to retry after the connection dropped.
  String? _retrying;
  int _received = 0;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeService());
  }

  Future<void> _initializeService() async {
    final websiteUri = await ContentServerSettings.load();
    if (!mounted) return;
    _service = ContentUpdateService(websiteUri: websiteUri);
    await _check();
    if (mounted && widget.autoDownload && _current == false) {
      await _download();
    }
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
      _paused = false;
      _error = null;
      _retrying = null;
      _received = 0;
      _total = manifest.totalBytes + manifest.databaseSize;
    });
    try {
      // Resume against the latest publication and transport links, including
      // server fixes deployed while this screen was open.
      final latest = await service.check();
      if (!mounted) return;
      setState(() {
        _manifest = latest;
        _total = latest.totalBytes + latest.databaseSize;
      });
      await service.download(
        latest,
        onProgress: (received, total) {
          if (!mounted) return;
          if (received - _received < 1024 * 1024 && received < total) return;
          setState(() {
            _received = received;
            _total = total;
            _retrying = null;
          });
        },
        onRetry: (error, wait) {
          if (!mounted) return;
          final reason = error.toString().split(', uri =').first;
          setState(
            () => _retrying =
                '$reason. Trying again in ${wait.inSeconds} seconds. '
                'Completed files and saved partial data are kept.',
          );
        },
      );
      if (!mounted) return;
      // The banner now says to reopen the app to finish.
      try {
        unawaited(context.read<UpdateChecker>().checkNow());
      } on ProviderNotFoundException {
        // Shown on its own, as in some tests.
      }
      setState(() {
        _downloading = false;
        _ready = true;
      });
    } on DownloadPaused {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _paused = true;
        _retrying = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = error.toString();
      });
    }
  }

  void _pause() => _service?.pause();

  Future<void> _closeToApply() async {
    // Startup installs the staged database before SQLite opens it.
    await windowManager.close();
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
          'Download the latest lessons, pictures, videos and virtual labs. '
          'If the connection drops it keeps trying, and you can pause and '
          'continue at any time; nothing downloaded is lost. Learner progress '
          'and results stay on this computer.',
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
                const Text('Checking the website for updates…'),
              ] else if (_error != null) ...[
                Text(
                  _manifest == null
                      ? 'We could not reach the website'
                      : 'Download interrupted',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  _manifest == null
                      ? 'Check your internet connection. If the website has changed, you can enter its new address in Settings.'
                      : 'Reconnect to the internet and resume. Your partial download is saved. If the website has changed, you can update its address in Settings.',
                  style: const TextStyle(color: Brand.muted),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('More details'),
                  children: [SelectableText(_error!)],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _manifest == null ? _check : _download,
                      icon: Icon(
                        _manifest == null ? Icons.refresh : Icons.download,
                      ),
                      label: Text(
                        _manifest == null ? 'Check again' : 'Resume download',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go('/settings'),
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Change website address'),
                    ),
                  ],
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
              ] else if (_paused) ...[
                Text('Download paused', style: text.titleLarge),
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: _total > 0
                      ? (_received / _total).clamp(0.0, 1.0)
                      : null,
                ),
                const SizedBox(height: 8),
                Text(
                  '${_formatBytes(_received)} of ${_formatBytes(_total)}. '
                  'Everything downloaded so far is kept, even if you close the app.',
                  style: const TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _download,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Continue download'),
                ),
              ] else if (_downloading) ...[
                Text('Downloading all content', style: text.titleLarge),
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
                if (_retrying != null) ...[
                  const SizedBox(height: 8),
                  Text(_retrying!, style: const TextStyle(color: Brand.amber)),
                ],
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _pause,
                  icon: const Icon(Icons.pause),
                  label: const Text('Pause'),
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
