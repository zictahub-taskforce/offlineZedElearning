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
          title: 'Welcome to ${session.grade.name}',
          message: 'Pick up where you left off or explore your subjects.',
        ),
        const SizedBox(height: 22),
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

/// Welcome hero inspired by the live site's landing page.
class _Greeting extends StatelessWidget {
  const _Greeting({
    required this.name,
    required this.title,
    required this.message,
  });

  final String name;
  final String title;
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 650;
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0C4A6E), Color(0xFF07577B)],
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/pattern.png',
                    fit: BoxFit.cover,
                    opacity: const AlwaysStoppedAnimation(.13),
                  ),
                ),
                Positioned(right: -55, top: -70, child: circle(230, 0.07)),
                Positioned(left: -70, bottom: -110, child: circle(240, 0.06)),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    28,
                    30,
                    compact ? 28 : 205,
                    compact ? 140 : 32,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .24),
                          ),
                        ),
                        child: Text(
                          'ZM  ${_timeGreeting()}, $name',
                          style: const TextStyle(
                            color: Color(0xFFE0F2FE),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              height: 1.04,
                            ),
                      ),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 500),
                        child: Text(
                          message,
                          style: const TextStyle(
                            color: Color(0xFFBAE6FD),
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: compact ? 8 : 28,
                  bottom: 0,
                  child: Image.asset(
                    'assets/images/student.png',
                    height: compact ? 122 : 206,
                    excludeFromSemantics: true,
                  ),
                ),
                if (!compact)
                  const Positioned(right: 20, top: 25, child: _AlignedBadge()),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _timeGreeting() {
  final hour = DateTime.now().hour;
  if (hour < 5) return 'Studying late';
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  if (hour < 21) return 'Good evening';
  return 'Burning the midnight oil';
}

class _AlignedBadge extends StatelessWidget {
  const _AlignedBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: .2)),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.menu_book_rounded, color: Colors.white, size: 19),
        SizedBox(width: 8),
        Text(
          'Aligned to ECZ',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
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
