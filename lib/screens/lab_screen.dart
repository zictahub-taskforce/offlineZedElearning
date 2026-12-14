import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:webview_windows/webview_windows.dart';

import '/data/labs.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// One virtual lab, running in Windows' built-in browser engine (WebView2).
class LabScreen extends StatefulWidget {
  const LabScreen(this.index, {super.key});

  /// Position in [LabLibrary.labs].
  final int index;

  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  final _controller = WebviewController();
  bool _ready = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final library = context.read<LabLibrary>();
    try {
      if (await WebviewController.getWebViewVersion() == null) {
        setState(
          () => _problem =
              'Labs need Microsoft Edge WebView2, which is missing on this '
              'computer. Install it from the zedElearning installer, or from '
              'microsoft.com/edge/webview2.',
        );
        return;
      }
      await _controller.initialize();
      await _controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      await _controller.setBackgroundColor(Colors.white);
      await _controller.loadUrl(
        '${await library.address(library.labs[widget.index])}',
      );
      if (mounted) setState(() => _ready = true);
    } on Object catch (e) {
      if (mounted) setState(() => _problem = 'The lab could not start: $e');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.read<LabLibrary>();
    if (widget.index < 0 || widget.index >= library.labs.length) {
      return const EmptyState(image: 'error', title: 'This lab does not exist');
    }
    final lab = library.labs[widget.index];
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Brand.line)),
          ),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: () => context.go('/labs'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('All labs'),
              ),
              const SizedBox(width: 12),
              SubjectIcon(lab.subject, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  lab.title,
                  style: Theme.of(context).textTheme.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Start again',
                onPressed: _ready ? _controller.reload : null,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Expanded(
          child: _problem != null
              ? EmptyState(image: 'error', title: _problem!)
              : _ready
              ? Webview(_controller)
              : const Center(child: CircularProgressIndicator()),
        ),
      ],
    );
  }
}
