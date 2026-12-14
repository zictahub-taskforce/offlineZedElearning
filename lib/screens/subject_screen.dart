import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// A subject's topics and lessons, with the learner's progress.
class SubjectScreen extends StatelessWidget {
  const SubjectScreen(this.syllabusId, {super.key});

  final int syllabusId;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final text = Theme.of(context).textTheme;
    final subject = session.subject(syllabusId);
    final done = session.completedIn(subject);
    final total = subject.lessonIds.length;
    return AsyncView<List<Topic>>(
      load: () => session.content.outline(syllabusId),
      builder: (context, topics) {
        // Open the first topic that still has something to do.
        final current = topics.indexWhere(
          (t) => t.lessons.any(
            (l) => !(session.lessonProgress(l.id)?.isComplete ?? false),
          ),
        );
        return PageBody(
          maxWidth: 900,
          children: [
            Wrap(
              spacing: 20,
              runSpacing: 16,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubjectIcon(subject.name, size: 60),
                    const SizedBox(width: 18),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(subject.name, style: text.displaySmall),
                        Text(
                          '${subject.gradeName} · '
                          '${plural(topics.length, 'topic')}',
                          style: const TextStyle(color: Brand.muted),
                        ),
                      ],
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: () => context.go('/exam/$syllabusId'),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    foregroundColor: Brand.danger,
                    side: const BorderSide(color: Brand.danger),
                  ),
                  icon: const Icon(Icons.quiz_outlined),
                  label: const Text('Practice exam'),
                ),
              ],
            ),
            const SizedBox(height: 22),
            CardGrid.stats(
              children: [
                StatCard.lessons('$total'),
                StatCard.assessments('${subject.assessmentCount}'),
                StatCard.completed('$done'),
              ],
            ),
            const SizedBox(height: 18),
            ProgressBar(done / total, color: subjectStyle(subject.name).$2),
            const SizedBox(height: 26),
            for (final (i, topic) in topics.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _TopicTile(topic, startOpen: i == current),
              ),
          ],
        );
      },
    );
  }
}

class _TopicTile extends StatelessWidget {
  const _TopicTile(this.topic, {required this.startOpen});

  final Topic topic;
  final bool startOpen;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final lessons = topic.lessons.toList();
    final done = lessons
        .where((l) => session.lessonProgress(l.id)?.isComplete ?? false)
        .length;
    return Panel(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        initiallyExpanded: startOpen,
        shape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        childrenPadding: const EdgeInsets.only(bottom: 10),
        title: Text(topic.name, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(
          done == 0
              ? plural(lessons.length, 'lesson')
              : '$done of ${plural(lessons.length, 'lesson')} done',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        children: [
          for (final subtopic in topic.subtopics) ...[
            // Often a topic's only subtopic just repeats its name.
            if (topic.subtopics.length > 1 ||
                subtopic.name.toLowerCase() != topic.name.toLowerCase())
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subtopic.name,
                    style: const TextStyle(
                      color: Brand.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            for (final lesson in subtopic.lessons) _LessonTile(lesson),
          ],
        ],
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile(this.lesson);

  final LessonRef lesson;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final percent = session.lessonProgress(lesson.id)?.percent ?? 0;
    final progressColor = percent >= 100
        ? Brand.success
        : percent > 0
        ? Brand.orange
        : Brand.blue;
    final best = lesson.assessmentId == null
        ? null
        : session.bestAttempt(lesson.assessmentId!);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: percent >= 100
          ? const Icon(
              Icons.check_circle,
              color: Brand.success,
              semanticLabel: 'Done',
            )
          : percent > 0
          ? const Icon(
              Icons.play_circle,
              color: Color(0xFFE3A008),
              semanticLabel: 'In progress',
            )
          : const Icon(Icons.circle_outlined, color: Color(0xFFB8C2CE)),
      title: Text(lesson.name),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Row(
          children: [
            Expanded(child: ProgressBar(percent / 100, color: progressColor)),
            const SizedBox(width: 10),
            Text(
              '$percent% complete',
              style: TextStyle(
                color: percent >= 100 ? Brand.success : Brand.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      trailing: lesson.assessmentId == null
          ? null
          : TextButton(
              onPressed: () => context.go('/assessment/${lesson.assessmentId}'),
              child: Text(
                best == null
                    ? 'Assessment'
                    : 'Best score ${best.percent.round()}%',
              ),
            ),
      onTap: () => context.go('/lesson/${lesson.id}'),
    );
  }
}
