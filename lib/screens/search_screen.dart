import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/widgets/common.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  Timer? _wait;
  String _query = '';

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _changed(String value) {
    _wait?.cancel();
    _wait = Timer(
      const Duration(milliseconds: 250),
      () => setState(() => _query = value.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final text = Theme.of(context).textTheme;
    return PageBody(
      maxWidth: 900,
      children: [
        Text('Search', style: text.displaySmall),
        const SizedBox(height: 18),
        TextField(
          autofocus: true,
          onChanged: _changed,
          decoration: const InputDecoration(
            hintText: 'For example, photosynthesis or quadratic',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 22),
        if (_query.length >= 2)
          AsyncView<List<LessonRef>>(
            key: ValueKey(_query),
            load: () =>
                session.content.search(_query, gradeId: session.gradeId),
            builder: (context, lessons) => lessons.isEmpty
                ? Panel(
                    child: EmptyState(
                      image: 'no_matches',
                      title: 'No lessons match "$_query"',
                      message: 'Check the spelling, or try a shorter word.',
                    ),
                  )
                : Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, l) in lessons.indexed) ...[
                          if (i > 0) const Divider(),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                            ),
                            title: Text(l.name),
                            subtitle: Text(l.context, style: text.bodySmall),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.go('/lesson/${l.id}'),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
      ],
    );
  }
}
