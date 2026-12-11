import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final text = Theme.of(context).textTheme;
    final average = session.averageScore;
    final attempts = session.attempts;
    return PageBody(
      maxWidth: 900,
      children: [
        Text('My progress', style: text.displaySmall),
        const SizedBox(height: 22),
        CardGrid.stats(
          children: [
            StatCard.completed('${session.lessonsCompleted}'),
            StatCard.assessments(
              '${attempts.length}',
              label: 'Assessments taken',
            ),
            StatCard.score(average == null ? '–' : '${average.round()}%'),
          ],
        ),
        const SizedBox(height: 28),
        Text('${session.grade.name} lessons', style: text.titleLarge),
        const SizedBox(height: 14),
        Panel(
          child: Column(
            children: [
              for (final s in session.gradeSubjects)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      SizedBox(width: 130, child: Text(s.name)),
                      Expanded(
                        child: ProgressBar(
                          session.completedIn(s) / s.lessonIds.length,
                          color: subjectStyle(s.name).$2,
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: Text(
                          '${session.completedIn(s)} of ${s.lessonIds.length}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(color: Brand.muted),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Text('Results', style: text.titleLarge),
        const SizedBox(height: 14),
        if (attempts.isEmpty)
          const Panel(
            child: EmptyState(
              image: 'nothing_yet',
              title: 'No results yet',
              message:
                  'Finish a lesson, then take its assessment. '
                  'Your scores will be listed here.',
            ),
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, a) in attempts.indexed) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    title: Text(a.title),
                    subtitle: Text(shortDate(a.taken), style: text.bodySmall),
                    trailing: Text(
                      '${a.percent.round()}%',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: a.percent >= 50 ? Brand.success : Brand.amber,
                      ),
                    ),
                    onTap: () => context.go('/results/${a.id}'),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
