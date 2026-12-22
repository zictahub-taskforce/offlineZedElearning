import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/data/question_marking.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';
import '/widgets/content_html.dart';
import '/widgets/question_input.dart';

/// A lesson's assessment, or a practice exam drawn from a whole subject.
/// Shown without the sidebar so nothing interrupts it.
class AssessmentScreen extends StatelessWidget {
  const AssessmentScreen.assessment(int this.assessmentId, {super.key})
    : syllabusId = null;
  const AssessmentScreen.exam(int this.syllabusId, {super.key})
    : assessmentId = null;

  final int? assessmentId;
  final int? syllabusId;

  Future<(String, List<Question>)> _load(Session session) async {
    final id = assessmentId;
    if (id != null) {
      return (
        await session.content.assessmentName(id),
        await session.content.assessmentQuestions(id),
      );
    }
    final subject = session.subject(syllabusId!);
    return (
      '${subject.gradeName} ${subject.name} practice exam',
      await session.content.examQuestions(syllabusId!),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AsyncView<(String, List<Question>)>(
      load: () => _load(context.read<Session>()),
      builder: (context, data) => data.$2.isEmpty
          ? EmptyState(
              image: 'nothing_yet',
              title: 'There are no questions here yet',
              action: OutlinedButton(
                onPressed: () => context.go('/home'),
                child: const Text('Back to home'),
              ),
            )
          : _Sitting(
              title: data.$1,
              questions: data.$2,
              assessmentId: assessmentId,
              syllabusId: syllabusId,
            ),
    ),
  );
}

class _Sitting extends StatefulWidget {
  const _Sitting({
    required this.title,
    required this.questions,
    this.assessmentId,
    this.syllabusId,
  });

  final String title;
  final List<Question> questions;
  final int? assessmentId;
  final int? syllabusId;

  @override
  State<_Sitting> createState() => _SittingState();
}

class _SittingState extends State<_Sitting> {
  final _answers = <int, Object?>{};
  final _scroll = ScrollController();
  int _index = 0;
  bool _submitting = false;

  List<Question> get questions => widget.questions;
  int get _answered =>
      questions.where((q) => isQuestionAnswered(q, _answers[q.id])).length;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    setState(() => _index = index);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _leave() async {
    if (_answered > 0 &&
        !await confirm(
          context,
          title: 'Leave without finishing?',
          message: 'Your answers will not be saved.',
          action: 'Leave',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    final syllabusId = widget.syllabusId;
    context.go(syllabusId == null ? '/home' : '/subject/$syllabusId');
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final missing = questions.length - _answered;
    if (missing > 0 &&
        !await confirm(
          context,
          title: 'Submit with ${plural(missing, 'question')} unanswered?',
          message: 'Unanswered questions get no marks.',
          action: 'Submit',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _submitting = true);
    final marked = [for (final q in questions) review(q, _answers[q.id])];
    try {
      final id = await context.read<Session>().saveAttempt(
        Attempt(
          assessmentId: widget.assessmentId,
          syllabusId: widget.syllabusId,
          title: widget.title,
          earned: marked.fold(0, (sum, m) => sum + m.earned),
          outOf: marked.fold(0, (sum, m) => sum + m.outOf),
          taken: DateTime.now(),
          answers: marked,
        ),
      );
      if (mounted) context.go('/results/$id');
    } on Object {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save your results. Your answers are still here. Please try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final q = questions[_index];
    final last = _index == questions.length - 1;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Brand.line)),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Leave',
                onPressed: _leave,
                icon: const Icon(Icons.close),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  style: text.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 16),
              Text(
                '$_answered of ${questions.length} answered',
                style: const TextStyle(color: Brand.muted),
              ),
            ],
          ),
        ),
        ProgressBar(_answered / questions.length),
        Expanded(
          child: PageBody(
            controller: _scroll,
            maxWidth: 820,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, question) in questions.indexed)
                    _NumberButton(
                      number: i + 1,
                      current: i == _index,
                      answered: isQuestionAnswered(
                        question,
                        _answers[question.id],
                      ),
                      onTap: () => _goTo(i),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Panel(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Question ${_index + 1}',
                      style: const TextStyle(
                        color: Brand.blue,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    // A fill-in question's text is the answered sentence.
                    if (q.type == 'fillintheblanksnew' && !q.legacyBlanks)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Fill in the missing words.',
                          style: TextStyle(fontSize: 18),
                        ),
                      )
                    else ...[
                      const SizedBox(height: 8),
                      ContentHtml(q.text, fontSize: 19),
                    ],
                    const SizedBox(height: 22),
                    if (markAnswer(q, null).outOf == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          // Most are essays, letters and reading practice,
                          // which only a teacher can mark.
                          q.type == 'shortanswer'
                              ? 'This is a writing task. Write your answer, then go over it '
                                    'with your teacher. It does not count towards your score.'
                              : 'This question has no answer to check against, so it does '
                                    'not count towards your score.',
                          style: const TextStyle(color: Brand.muted),
                        ),
                      ),
                    QuestionInput(
                      key: ValueKey(q.id),
                      question: q,
                      answer: _answers[q.id],
                      onChanged: (a) => setState(() => _answers[q.id] = a),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  if (_index > 0)
                    OutlinedButton(
                      onPressed: () => _goTo(_index - 1),
                      child: const Text('Previous'),
                    ),
                  const Spacer(),
                  if (last)
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: const Text('Submit answers'),
                    )
                  else
                    FilledButton(
                      onPressed: () => _goTo(_index + 1),
                      child: const Text('Next question'),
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

class _NumberButton extends StatelessWidget {
  const _NumberButton({
    required this.number,
    required this.current,
    required this.answered,
    required this.onTap,
  });

  final int number;
  final bool current;
  final bool answered;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Question $number${answered ? ', answered' : ''}',
    excludeSemantics: true,
    child: Material(
      color: answered ? const Color(0xFFD3E6F8) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: current ? Brand.blue : Brand.line,
          width: current ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 36,
          child: Center(
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 14,
                fontWeight: current ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
