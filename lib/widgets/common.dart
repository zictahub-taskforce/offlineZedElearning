import 'package:flutter/material.dart';

import '/theme.dart';

/// Loads something once and shows it, with loading and error states. Give it a
/// key that changes when [load] should run again.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return EmptyState(
          image: 'error',
          title: 'This could not be opened',
          message: '${snapshot.error}',
          action: OutlinedButton(
            onPressed: () => setState(() => _future = widget.load()),
            child: const Text('Try again'),
          ),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return widget.builder(context, snapshot.data as T);
    },
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.image,
    required this.title,
    this.message = '',
    this.action,
  });

  /// Name of an illustration in assets/images.
  final String image;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/images/$image.png',
            height: 150,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          if (message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message,
              style: const TextStyle(color: Brand.muted),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}

/// A white card, clickable when [onTap] is given.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Brand.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Scrollable page content at a comfortable width.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.maxWidth = 1080,
    this.controller,
  });

  final List<Widget> children;
  final double maxWidth;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: controller,
    padding: const EdgeInsets.fromLTRB(28, 24, 28, 48),
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class ProgressBar extends StatelessWidget {
  const ProgressBar(this.value, {super.key, this.color = Brand.blue});

  /// From 0 to 1.
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: LinearProgressIndicator(
      value: value,
      minHeight: 7,
      color: color,
      backgroundColor: Brand.line,
    ),
  );
}

/// A headline number, coloured like the web platform's dashboard cards.
class StatCard extends StatelessWidget {
  const StatCard.lessons(this.value, {super.key})
    : label = 'Lessons',
      icon = Icons.tv,
      color = Brand.orange,
      background = const Color(0xFFFFF1E6);
  const StatCard.assessments(
    this.value, {
    super.key,
    this.label = 'Assessments',
  }) : icon = Icons.assignment_turned_in,
       color = Brand.purple,
       background = const Color(0xFFF1EAFF);
  const StatCard.completed(this.value, {super.key})
    : label = 'Completed lessons',
      icon = Icons.military_tech,
      color = const Color(0xFF0A9B6A),
      background = const Color(0xFFE2F8F0);
  const StatCard.score(this.value, {super.key})
    : label = 'Average best score',
      icon = Icons.star,
      color = Brand.orange,
      background = const Color(0xFFFFF1E6);

  final String value;
  final String label;
  final IconData icon;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(icon, color: color, size: 42),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: Theme.of(context).textTheme.headlineMedium),
              Text(label, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ],
    ),
  );
}

class SubjectIcon extends StatelessWidget {
  const SubjectIcon(this.subject, {super.key, this.size = 46});

  final String subject;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = subjectStyle(subject);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: Icon(icon, color: color, size: size * 0.56),
    );
  }
}

/// Cards in as many equal columns as fit.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.children,
    this.minWidth = 250,
    this.maxColumns = 4,
  });

  /// Three stat cards side by side, even in a small window.
  const CardGrid.stats({super.key, required this.children})
    : minWidth = 210,
      maxColumns = 3;

  final List<Widget> children;
  final double minWidth;
  final int maxColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 16.0;
      final columns = ((box.maxWidth + gap) / (minWidth + gap)).floor().clamp(
        1,
        maxColumns,
      );
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final c in children)
            // Avoid rounding up past the row and wrapping early.
            SizedBox(width: width - 0.01, child: c),
        ],
      );
    },
  );
}

/// Asks before something that loses work. True if the user agreed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(message),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: Brand.danger)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

String plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
