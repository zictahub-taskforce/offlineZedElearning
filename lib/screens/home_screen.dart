import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final text = Theme.of(context).textTheme;
    final name = session.profile?.name.split(' ').first ?? '';
    final unfinished = session.unfinished
        .take(3)
        .map((p) => p.lessonId)
        .toList();
    return PageBody(
      children: [
        _Greeting(
          name: name,
          message: unfinished.isEmpty
              ? 'Pick a subject in ${session.grade.name} to start.'
              : 'Carry on with a lesson, or pick a subject.',
        ),
        const SizedBox(height: 18),
        CardGrid.stats(
          children: [
            StatCard.lessons('${_sum(session, (s) => s.lessonIds.length)}'),
            StatCard.assessments('${_sum(session, (s) => s.assessmentCount)}'),
            StatCard.completed('${_sum(session, session.completedIn)}'),
          ],
        ),
        if (unfinished.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text('Carry on', style: text.titleLarge),
          const SizedBox(height: 14),
          AsyncView<List<LessonRef>>(
            key: ValueKey(unfinished.join(',')),
            load: () => session.content.lessonsById(unfinished),
            builder: (context, lessons) => CardGrid(
              minWidth: 290,
              children: [
                for (final l in lessons)
                  _ContinueCard(l, session.lessonProgress(l.id)?.percent ?? 0),
              ],
            ),
          ),
        ],
        const SizedBox(height: 32),
        Text('${session.grade.name} subjects', style: text.titleLarge),
        const SizedBox(height: 14),
        CardGrid(
          children: [
            for (final s in session.gradeSubjects)
              _SubjectCard(s, session.completedIn(s)),
          ],
        ),
      ],
    );
  }
}

int _sum(Session session, int Function(Subject) count) =>
    session.gradeSubjects.fold(0, (sum, s) => sum + count(s));

/// The green welcome card from the web platform's dashboard.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.name, required this.message});

  final String name;
  final String message;

  @override
  Widget build(BuildContext context) {
    Widget circle(double size, double opacity) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: Brand.green,
        child: Stack(
          children: [
            Positioned(right: -50, top: -50, child: circle(200, 0.22)),
            Positioned(right: 120, bottom: -40, child: circle(130, 0.14)),
            Positioned(
              right: 36,
              bottom: 0,
              child: Image.asset(
                'assets/images/student.png',
                height: 138,
                excludeFromSemantics: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 38, 210, 38),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hello, $name',
                    style: Theme.of(
                      context,
                    ).textTheme.displaySmall?.copyWith(color: Brand.navy),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    style: const TextStyle(fontSize: 18, color: Brand.navy),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard(this.lesson, this.percent);

  final LessonRef lesson;
  final int percent;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: () => context.go('/lesson/${lesson.id}'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          lesson.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          lesson.context,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: ProgressBar(percent / 100)),
            const SizedBox(width: 12),
            Text(
              '$percent%',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SubjectCard extends StatelessWidget {
  const _SubjectCard(this.subject, this.completed);

  final Subject subject;
  final int completed;

  @override
  Widget build(BuildContext context) {
    final total = subject.lessonIds.length;
    return Panel(
      onTap: () => context.go('/subject/${subject.syllabusId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SubjectIcon(subject.name),
          const SizedBox(height: 16),
          Text(subject.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            completed == 0
                ? plural(total, 'lesson')
                : '$completed of ${plural(total, 'lesson')} done',
            style: const TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 16),
          ProgressBar(completed / total, color: subjectStyle(subject.name).$2),
        ],
      ),
    );
  }
}
