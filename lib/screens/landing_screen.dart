import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';

/// The first page learners see after choosing their local profile.
class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final name = session.profile?.name.split(' ').first ?? '';
    return PageBody(
      children: [
        _LandingHero(name: name),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDCECF5)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x101F4660),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Across all grades',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: Brand.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your complete learning library on this computer.',
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 14),
              CardGrid.stats(
                children: [
                  StatCard.lessons(
                    '${_countAll(session.subjects, (s) => s.lessonIds.length)}',
                  ),
                  StatCard.assessments(
                    '${_countAll(session.subjects, (s) => s.assessmentCount)}',
                  ),
                  StatCard.completed(
                    '${_countAll(session.subjects, session.completedIn)}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFDCECF5)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x141F4660),
                blurRadius: 26,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE0F2FE),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.school,
                      color: Brand.blue,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: 9),
                  const Text(
                    'PICK YOUR GRADE',
                    style: TextStyle(
                      color: Color(0xFF0369A1),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Your trusted platform for Zambian education.',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Brand.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose a grade to see its lessons, virtual labs, past papers and assessments. Your progress is saved in your profile.',
                style: TextStyle(color: Brand.muted, height: 1.45),
              ),
              const SizedBox(height: 20),
              CardGrid(
                minWidth: 220,
                maxColumns: 3,
                children: [
                  for (var i = 0; i < session.grades.length; i++)
                    _LandingGradeCard(
                      grade: session.grades[i],
                      selected: session.gradeId == session.grades[i].id,
                      subjects: session.subjects
                          .where((s) => s.gradeId == session.grades[i].id)
                          .toList(),
                      completedIn: session.completedIn,
                      color: [
                        const Color(0xFF0B9FAF),
                        Brand.purple,
                        Brand.orange,
                      ][i % 3],
                      onTap: () {
                        session.setGrade(session.grades[i].id);
                        context.go('/home');
                      },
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

class _LandingGradeCard extends StatelessWidget {
  const _LandingGradeCard({
    required this.grade,
    required this.selected,
    required this.subjects,
    required this.completedIn,
    required this.color,
    required this.onTap,
  });

  final Grade grade;
  final bool selected;
  final List<Subject> subjects;
  final int Function(Subject) completedIn;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lessons = _countAll(subjects, (s) => s.lessonIds.length);
    final complete = _countAll(subjects, completedIn);
    final progress = lessons == 0 ? 0.0 : complete / lessons;
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? Colors.white : Colors.transparent,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 170),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color, Color.lerp(color, Colors.black, .16)!],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      grade.name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle : Icons.arrow_forward,
                    color: Colors.white,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                plural(lessons, 'lesson'),
                style: TextStyle(color: Colors.white.withValues(alpha: .9)),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Progress',
                    style: TextStyle(color: Colors.white.withValues(alpha: .9)),
                  ),
                  Text(
                    '${(progress * 100).round()}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: .25),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

int _countAll(Iterable<Subject> subjects, int Function(Subject) count) =>
    subjects.fold(0, (sum, subject) => sum + count(subject));

class _LandingHero extends StatelessWidget {
  const _LandingHero({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 650;
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Brand.deep, Color(0xFF07577B)],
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
              Padding(
                padding: EdgeInsets.fromLTRB(
                  28,
                  30,
                  compact ? 28 : 195,
                  compact ? 138 : 32,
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
                        'ZM  ${_greeting()}, $name',
                        style: const TextStyle(
                          color: Color(0xFFE0F2FE),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Your secondary\nschool journey\n',
                          ),
                          const TextSpan(
                            text: 'starts here.',
                            style: TextStyle(color: Color(0xFFFDE68A)),
                          ),
                        ],
                      ),
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        height: 1.04,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Lessons, virtual labs and past papers aligned to the Zambian curriculum — ready to learn offline.',
                      style: TextStyle(
                        color: Color(0xFFBAE6FD),
                        fontSize: 16,
                        height: 1.5,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 18),
                      const _EczBadge(),
                    ],
                  ],
                ),
              ),
              Positioned(
                right: compact ? 8 : 24,
                bottom: 0,
                child: Image.asset(
                  'assets/images/student.png',
                  height: compact ? 122 : 220,
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _EczBadge extends StatelessWidget {
  const _EczBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(13),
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

String _greeting() {
  final hour = DateTime.now().hour;
  if (hour < 5) return 'Studying late';
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  if (hour < 21) return 'Good evening';
  return 'Burning the midnight oil';
}
