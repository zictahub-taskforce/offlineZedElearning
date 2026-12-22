import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '/state/update_checker.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Shows the content download, which runs for the whole app: leaving this
/// page doesn't stop it, and coming back shows where it has got to.
class ContentUpdateScreen extends StatefulWidget {
  const ContentUpdateScreen({super.key, this.autoDownload = false});

  /// Opened from "Download update": start straight away.
  final bool autoDownload;

  @override
  State<ContentUpdateScreen> createState() => _ContentUpdateScreenState();
}

class _ContentUpdateScreenState extends State<ContentUpdateScreen> {
  @override
  void initState() {
    super.initState();
    final updates = context.read<UpdateChecker>();
    // After the first frame: both report progress straight away, which
    // mustn't happen while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.autoDownload) {
        unawaited(updates.download());
      } else if (updates.status != UpdateStatus.downloading) {
        unawaited(updates.checkNow());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final updates = context.watch<UpdateChecker>();
    final text = Theme.of(context).textTheme;
    return PageBody(
      maxWidth: 760,
      children: [
        Text('Update lessons', style: text.displaySmall),
        const SizedBox(height: 6),
        const Text(
          'Download the latest lessons, pictures, videos and virtual labs. '
          'It carries on while you use the app, keeps going if the connection '
          'drops, and continues after a restart. Pause at any time; nothing '
          'downloaded is lost. Learner progress and results stay on this computer.',
          style: TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 24),
        Panel(child: _body(context, updates, text)),
      ],
    );
  }

  Widget _body(BuildContext context, UpdateChecker updates, TextTheme text) {
    final latest = updates.latest;
    switch (updates.status) {
      case UpdateStatus.downloading || UpdateStatus.paused:
        final paused = updates.status == UpdateStatus.paused;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              paused ? 'Download paused' : 'Downloading new content',
              style: text.titleLarge,
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(value: updates.fraction),
            const SizedBox(height: 8),
            Text(
              updates.total == 0
                  ? 'Getting ready…'
                  : '${formatBytes(updates.received)} of ${formatBytes(updates.total)}'
                        '${paused ? '. Everything downloaded so far is kept, even if you close the app.' : ''}',
              style: const TextStyle(color: Brand.muted),
            ),
            if (updates.retrying != null) ...[
              const SizedBox(height: 8),
              Text(
                updates.retrying!,
                style: const TextStyle(color: Brand.amber),
              ),
            ],
            const SizedBox(height: 16),
            paused
                ? FilledButton.icon(
                    onPressed: updates.download,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Continue download'),
                  )
                : OutlinedButton.icon(
                    onPressed: updates.pause,
                    icon: const Icon(Icons.pause),
                    label: const Text('Pause'),
                  ),
          ],
        );
      case UpdateStatus.readyToInstall:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
              // Startup installs the staged content before the database opens.
              onPressed: windowManager.close,
              icon: const Icon(Icons.close),
              label: const Text('Close app'),
            ),
          ],
        );
      case UpdateStatus.failed:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The download stopped',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Everything downloaded so far is kept. Try again; if it keeps '
              'stopping, the website may need its content rebuilt.',
              style: TextStyle(color: Brand.muted),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('More details'),
              children: [SelectableText(updates.error ?? '')],
            ),
            FilledButton.icon(
              onPressed: updates.download,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        );
      case UpdateStatus.available:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('New content is available', style: text.titleLarge),
            const SizedBox(height: 8),
            Text(
              '${latest?.files.length ?? 0} lessons, pictures, videos and lab files'
              ' · ${formatBytes(latest == null ? 0 : latest.totalBytes + latest.databaseSize)}'
              ' in total. Only what is new or changed is downloaded.',
              style: const TextStyle(color: Brand.muted),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: updates.download,
              icon: const Icon(Icons.download),
              label: const Text('Download update'),
            ),
          ],
        );
      case UpdateStatus.upToDate:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.cloud_done_outlined, color: Brand.green, size: 40),
            const SizedBox(height: 12),
            Text('You have the latest content', style: text.titleLarge),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: updates.checking ? null : updates.checkNow,
              icon: const Icon(Icons.refresh),
              label: const Text('Check again'),
            ),
          ],
        );
      case UpdateStatus.unknown:
        if (updates.checking) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(),
              SizedBox(height: 16),
              Text('Checking the website for updates…'),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'We could not reach the website',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Check the internet connection. The app also checks by itself '
              'every hour. If the website has moved, enter its new address in '
              'Settings.',
              style: TextStyle(color: Brand.muted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: updates.checkNow,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Check again'),
                ),
                TextButton.icon(
                  onPressed: () => context.go('/settings'),
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Change website address'),
                ),
              ],
            ),
          ],
        );
    }
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
