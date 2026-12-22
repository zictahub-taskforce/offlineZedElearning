import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';
import '/widgets/content_html.dart';

/// A finished assessment: the score, then every question with its answer.
class ResultsScreen extends StatelessWidget {
  const ResultsScreen(this.attemptId, {super.key});

  final int attemptId;

  @override
  Widget build(BuildContext context) => AsyncView<Attempt?>(
    load: () => context.read<Session>().attempt(attemptId),
    builder: (context, attempt) => attempt == null
        ? const EmptyState(
            image: 'nothing_yet',
            title: 'This result no longer exists',
          )
        : PageBody(
            maxWidth: 820,
            children: [
              _ScoreCard(attempt),
              const SizedBox(height: 28),
              Text(
                'Your answers',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 14),
              for (final (i, a) in attempt.answers.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _AnswerCard(i + 1, a),
                ),
            ],
          ),
  );
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard(this.attempt);

  final Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = attempt.percent.round();
    final retake = attempt.assessmentId != null
        ? '/assessment/${attempt.assessmentId}'
        : '/exam/${attempt.syllabusId}';
    return Panel(
      padding: const EdgeInsets.all(28),
      child: Wrap(
        spacing: 32,
        runSpacing: 20,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox.square(
            dimension: 120,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: attempt.percent / 100,
                  strokeWidth: 11,
                  strokeCap: StrokeCap.round,
                  color: percent >= 50 ? Brand.success : Brand.amber,
                  backgroundColor: Brand.line,
                ),
                Center(child: Text('$percent%', style: text.headlineMedium)),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  percent >= 80
                      ? 'Excellent work'
                      : percent >= 50
                      ? 'Well done, you passed'
                      : 'Keep practising',
                  style: text.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${attempt.title}\n'
                  '${attempt.earned} of ${plural(attempt.outOf, 'mark')} · '
                  '${shortDate(attempt.taken)}',
                  style: const TextStyle(color: Brand.muted, height: 1.5),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () => context.go(retake),
                      child: const Text('Try again'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/home'),
                      child: const Text('Back to lessons'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard(this.number, this.item);

  final int number;
  final MarkedAnswer item;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = item.outOf == 0
        ? (Icons.rate_review_outlined, Brand.muted, 'For your teacher to mark')
        : item.earned == item.outOf
        ? (Icons.check_circle, Brand.success, 'Correct')
        : item.earned > 0
        ? (Icons.check_circle_outline, Brand.amber, 'Partly correct')
        : (
            Icons.cancel,
            Brand.danger,
            item.answer.isEmpty ? 'Not answered' : 'Incorrect',
          );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Question $number',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 6),
              Text(
                item.outOf > 1 ? '$label, ${item.earned}/${item.outOf}' : label,
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ContentHtml(item.question),
          if (item.answer.isNotEmpty) _line('Your answer', item.answer),
          if (item.correct.isNotEmpty && item.earned < item.outOf)
            _line('Correct answer', item.correct),
        ],
      ),
    );
  }

  Widget _line(String label, String html) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Brand.muted)),
        const SizedBox(height: 2),
        ContentHtml(html),
      ],
    ),
  );
}
