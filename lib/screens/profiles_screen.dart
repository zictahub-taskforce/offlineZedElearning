import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/app_shell.dart';
import '/widgets/common.dart';

/// Where the app opens: choose who is learning, or add someone.
class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({super.key});

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _open(Profile profile) async {
    await context.read<Session>().signIn(profile);
    if (mounted) context.go('/landing');
  }

  Future<void> _add() async {
    final session = context.read<Session>();
    final name = _name.text.trim();
    final taken = session.profiles.any(
      (p) => p.name.toLowerCase() == name.toLowerCase(),
    );
    setState(
      () => _error = name.isEmpty
          ? 'Enter your name to continue'
          : taken
          ? 'That name is already used on this computer'
          : null,
    );
    if (_error == null) await _open(await session.addProfile(name));
  }

  Future<void> _remove(Profile profile) async {
    final session = context.read<Session>();
    final ok = await confirm(
      context,
      title: 'Remove ${profile.name}?',
      message:
          'Their lesson progress and assessment results on this computer '
          'will be deleted. This cannot be undone.',
      action: 'Remove learner',
      destructive: true,
    );
    if (ok) await session.removeProfile(profile);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = _form(context, session);
    return Scaffold(
      backgroundColor: Colors.white,
      body: wide
          ? Row(
              children: [
                Expanded(flex: 5, child: _Welcome(session)),
                Expanded(flex: 6, child: form),
              ],
            )
          : form,
    );
  }

  Widget _form(BuildContext context, Session session) {
    final text = Theme.of(context).textTheme;
    final profiles = session.profiles;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (profiles.isNotEmpty) ...[
                Text("Who's learning?", style: text.displaySmall),
                const SizedBox(height: 6),
                const Text(
                  'Choose your name to carry on where you stopped.',
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 24),
                for (final p in profiles)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      onTap: () => _open(p),
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: Brand.blue,
                            child: Text(
                              initials(p.name),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              p.name,
                              style: text.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove ${p.name}',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Brand.muted,
                            ),
                            onPressed: () => _remove(p),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 26),
                Text('New here?', style: text.titleLarge),
              ] else ...[
                Text('Start learning', style: text.displaySmall),
                const SizedBox(height: 6),
                const Text(
                  'Enter your name so your progress is saved on this '
                  'computer. You don\'t need an account or internet.',
                  style: TextStyle(color: Brand.muted),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Your name',
                  errorText: _error,
                  counterText: '',
                ),
                onSubmitted: (_) => _add(),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _add,
                child: const Text('Start learning'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The brand panel from the web platform's login page.
class _Welcome extends StatelessWidget {
  const _Welcome(this.session);

  final Session session;

  @override
  Widget build(BuildContext context) {
    final lessons = session.subjects.fold(
      0,
      (sum, s) => sum + s.lessonIds.length,
    );
    return ColoredBox(
      color: Brand.deep,
      child: CustomPaint(
        painter: const _Bubbles(),
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Image.asset(
                    'assets/images/coat_of_arms.png',
                    height: 56,
                    semanticLabel: 'Republic of Zambia',
                  ),
                  const SizedBox(width: 18),
                  const Flexible(child: BrandName(size: 46)),
                ],
              ),
              const Spacer(),
              const Text.rich(
                TextSpan(
                  text: 'Your lessons,\neven ',
                  children: [
                    TextSpan(
                      text: 'without internet.',
                      style: TextStyle(color: Color(0xFFFDE68A)),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 40,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '$lessons lessons with assessments for Grades 10, 11 and 12.',
                style: const TextStyle(
                  color: Brand.sky,
                  fontSize: 18,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              Flexible(
                flex: 12,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Image.asset(
                    'assets/images/learn_online.png',
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Image.asset(
                    'assets/images/zictalogo.png',
                    height: 44,
                    semanticLabel: 'ZICTA',
                  ),
                  const SizedBox(width: 14),
                  const Flexible(
                    child: Text(
                      'Made and supported by ZICTA',
                      style: TextStyle(color: Brand.sky),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubbles extends CustomPainter {
  const _Bubbles();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final bubble = Paint()..color = Colors.white.withValues(alpha: 0.05);
    canvas
      ..drawCircle(const Offset(70, 30), 190, bubble)
      ..drawCircle(Offset(size.width - 130, size.height - 30), 230, bubble)
      ..drawCircle(Offset(size.width - 130, 270), 70, bubble)
      ..drawCircle(Offset(60, size.height - 200), 100, bubble);
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.07);
    for (var x = 12.0; x < size.width; x += 24) {
      for (var y = 12.0; y < size.height; y += 24) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_Bubbles oldDelegate) => false;
}
