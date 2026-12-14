import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/labs.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// Every virtual lab, filtered by subject.
class LabsScreen extends StatefulWidget {
  const LabsScreen({super.key});

  @override
  State<LabsScreen> createState() => _LabsScreenState();
}

class _LabsScreenState extends State<LabsScreen> {
  String? _subject;

  @override
  Widget build(BuildContext context) {
    final library = context.read<LabLibrary>();
    final text = Theme.of(context).textTheme;
    final shown = [
      for (final (i, lab) in library.labs.indexed)
        if (_subject == null || lab.subject == _subject) (i, lab),
    ];
    return PageBody(
      children: [
        Text('Virtual labs', style: text.displaySmall),
        const SizedBox(height: 4),
        Text(
          'Try experiments on screen. They all work without internet.',
          style: text.bodyLarge?.copyWith(color: Brand.muted),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final subject in [null, ...library.subjects])
              ChoiceChip(
                label: Text(subject ?? 'All'),
                selected: _subject == subject,
                showCheckmark: false,
                onSelected: (_) => setState(() => _subject = subject),
              ),
          ],
        ),
        const SizedBox(height: 20),
        CardGrid(
          minWidth: 260,
          children: [
            for (final (i, lab) in shown)
              Panel(
                onTap: () => context.go('/lab/$i'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SubjectIcon(lab.subject, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            lab.subject,
                            style: TextStyle(
                              color: subjectStyle(lab.subject).$2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(Icons.science_outlined, color: Brand.muted),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(lab.title, style: text.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      lab.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Brand.muted),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
