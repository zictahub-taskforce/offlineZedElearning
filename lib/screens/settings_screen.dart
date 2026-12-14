import 'package:flutter/material.dart';

import '/data/content_updates.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Advanced settings for the content source used by downloads and installers.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _controller = TextEditingController();
  Uri? _current;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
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
      _controller.text = value.toString();
      _loading = false;
    });
  }

  Future<void> _save({String? value}) async {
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
        const SnackBar(
          content: Text('This content server is already selected.'),
        ),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change the content server?'),
        content: SelectableText(
          'New address:\n$next\n\n'
          'Update lessons and installer downloads will use this address. '
          'A wrong or untrusted address can prevent updates or provide content '
          'you should not install. Use only an address supplied by your school '
          'or system administrator. Saved learner progress and scores are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change server'),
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
        _controller.text = next.toString();
        _saving = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Content server saved.')));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the content server: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PageBody(
      maxWidth: 760,
      children: [
        Text('Settings', style: text.displaySmall),
        const SizedBox(height: 6),
        const Text(
          'Advanced settings for this computer.',
          style: TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 24),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Content server', style: text.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'This is where lesson updates and offline installer builds get '
                'their content. New installations use the official address by default.',
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                enabled: !_loading && !_saving,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'HTTPS base URL',
                  hintText: 'https://elearningzambia.com/api/offline/v1/',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.link),
                ),
              ),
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
                    onPressed: _loading || _saving ? null : () => _save(),
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving…' : 'Save address'),
                  ),
                  TextButton(
                    onPressed: _loading || _saving
                        ? null
                        : () => _save(
                            value: ContentServerSettings.defaultBaseUrl,
                          ),
                    child: const Text('Restore official default'),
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
