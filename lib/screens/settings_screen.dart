import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '/data/content_updates.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Website configuration and whole-library update and installer actions.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _controller = TextEditingController();
  Uri? _current;
  String? _error;
  String? _buildError;
  bool _loading = true;
  bool _saving = false;
  bool _choosingFile = false;
  bool _building = false;
  bool _buildDone = false;
  String? _projectRoot;
  String _buildLog = '';

  bool get _websiteMatchesSaved {
    final current = _current;
    if (current == null) return false;
    try {
      return ContentServerSettings.validate(_controller.text) == current;
    } on FormatException {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _projectRoot = _findProjectRoot();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final value = await ContentServerSettings.load();
    if (!mounted) return;
    setState(() {
      _current = value;
      _controller.text = ContentServerSettings.websiteUrl(value);
      _loading = false;
    });
  }

  Future<void> _saveWebsite({String? value}) async {
    Uri next;
    try {
      next = ContentServerSettings.validate(value ?? _controller.text);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    setState(() => _error = null);
    if (next == _current) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That website is already selected.')),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change the website address?'),
        content: SelectableText(
          'New website:\n${ContentServerSettings.websiteUrl(next)}\n\n'
          'Lesson updates and offline installer downloads will use this website. '
          'The app adds the update address automatically. A wrong or untrusted '
          'website can prevent updates or provide content you should not install. '
          'Use an address supplied by your school or system administrator. '
          'Saved learner progress and scores are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change website'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ContentServerSettings.save(next);
      if (!mounted) return;
      setState(() {
        _current = next;
        _controller.text = ContentServerSettings.websiteUrl(next);
        _saving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Website address saved.')));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the website address: $error';
      });
    }
  }

  String? _findProjectRoot() {
    if (!Platform.isWindows) return null;
    var directory = Directory(p.dirname(Platform.resolvedExecutable));
    while (true) {
      final buildScript = File(
        p.join(directory.path, 'tool', 'build_offline_package.ps1'),
      );
      if (File(p.join(directory.path, 'pubspec.yaml')).existsSync() &&
          buildScript.existsSync()) {
        return directory.path;
      }
      final parent = directory.parent;
      if (parent.path == directory.path) return null;
      directory = parent;
    }
  }

  Future<String?> _chooseInstallerFile() async {
    const command = r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.SaveFileDialog
$dialog.Title = 'Save the offline installer'
$dialog.FileName = 'zedElearningOfflineSetup.exe'
$dialog.DefaultExt = 'exe'
$dialog.AddExtension = $true
$dialog.Filter = 'Windows installer (*.exe)|*.exe'
$dialog.OverwritePrompt = $true
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Write($dialog.FileName)
}
''';
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-WindowStyle',
      'Hidden',
      '-STA',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      command,
    ]);
    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell.exe',
        const [],
        result.stderr.toString(),
        result.exitCode,
      );
    }
    final path = result.stdout.toString().trim();
    return path.isEmpty ? null : path;
  }

  Future<void> _buildInstaller() async {
    final projectRoot = _projectRoot;
    final website = _current;
    if (projectRoot == null || website == null || _building || _choosingFile) {
      return;
    }
    setState(() {
      _choosingFile = true;
      _buildError = null;
      _buildLog = '';
    });
    String? outputFile;
    try {
      outputFile = await _chooseInstallerFile();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _choosingFile = false;
        _buildError = 'Could not open the save window: $error';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _choosingFile = false);
    if (outputFile == null) return;

    setState(() {
      _building = true;
      _buildDone = false;
      _buildError = null;
    });
    try {
      final script = p.join(projectRoot, 'tool', 'build_offline_package.ps1');
      final process = await Process.start('powershell.exe', [
        '-NoProfile',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script,
        '-WebsiteUrl',
        ContentServerSettings.websiteUrl(website),
        '-OutputFile',
        outputFile,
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
          _buildError =
              'The installer could not be built. Check the message below. If the website cannot be reached, correct its address here and try again.';
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _building = false;
        _buildError = 'Could not start the installer build: $error';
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
          .skip(lines.length > 6 ? lines.length - 6 : 0)
          .join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final busy = _loading || _saving || _choosingFile || _building;
    return PageBody(
      maxWidth: 760,
      children: [
        Text('Settings', style: text.displaySmall),
        const SizedBox(height: 6),
        const Text(
          'Manage lesson updates and the website they come from.',
          style: TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 24),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Update all lessons and media', style: text.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Download the latest lessons, pictures, videos and virtual labs '
                'together. If the connection drops, you can resume later.',
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy || !_websiteMatchesSaved
                    ? null
                    : () => context.go('/updates?download=1'),
                icon: const Icon(Icons.system_update_alt),
                label: const Text('Update all content'),
              ),
            ],
          ),
        ),
        if (_projectRoot != null) ...[
          const SizedBox(height: 16),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Build an offline installer', style: text.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Builds the Windows app with the latest available lessons, '
                  'media and labs, then creates a setup EXE and data parts. Copy them all to your USB drive.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This developer computer needs Flutter and Inno Setup 6 or 7 installed.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: busy || !_websiteMatchesSaved
                      ? null
                      : _buildInstaller,
                  icon: _building || _choosingFile
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.inventory_2_outlined),
                  label: Text(
                    _choosingFile
                        ? 'Choose a save location…'
                        : _building
                        ? 'Building installer…'
                        : 'Build installer EXE',
                  ),
                ),
                if (_buildDone) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Installer built and saved to the selected location.',
                    style: TextStyle(color: Brand.success),
                  ),
                ],
                if (_buildError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _buildError!,
                    style: const TextStyle(color: Brand.danger),
                  ),
                ],
                if (_buildLog.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SelectableText(
                    _buildLog,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Website address', style: text.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Enter the main website address, for example '
                'https://elearningzambia.com. The app adds the update address automatically.',
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                enabled: !busy,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Website address',
                  hintText: 'https://elearningzambia.com',
                  helperText:
                      'Just the website address; no extra path is needed.',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.language),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (!_loading && !_websiteMatchesSaved) ...[
                const SizedBox(height: 8),
                const Text(
                  'Save this website address before checking for updates or building an installer.',
                  style: TextStyle(color: Brand.amber),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Brand.danger)),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : () => _saveWebsite(),
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving…' : 'Save website'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _saveWebsite(
                            value: ContentServerSettings.defaultWebsiteUrl,
                          ),
                    child: const Text('Restore official website'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
