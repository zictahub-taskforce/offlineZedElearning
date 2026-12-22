import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '/data/error_log.dart';
import '/screens/assessment_screen.dart';
import '/screens/content_update_screen.dart';
import '/screens/home_screen.dart';
import '/screens/landing_screen.dart';
import '/screens/lab_screen.dart';
import '/screens/labs_screen.dart';
import '/screens/lesson_screen.dart';
import '/screens/profiles_screen.dart';
import '/screens/progress_screen.dart';
import '/screens/results_screen.dart';
import '/screens/search_screen.dart';
import '/screens/settings_screen.dart';
import '/screens/subject_screen.dart';
import '/state/session.dart';
import '/widgets/app_shell.dart';
import '/widgets/common.dart';

GoRouter buildRouter(Session session) {
  /// Pages that take an id are rebuilt from scratch when it changes.
  GoRoute page(String path, Widget Function(int id) build) => GoRoute(
    path: '$path/:id',
    pageBuilder: (_, state) => NoTransitionPage(
      key: ValueKey(state.uri.path),
      child: build(int.tryParse(state.pathParameters['id']!) ?? -1),
    ),
  );
  GoRoute tab(String path, Widget child) => GoRoute(
    path: path,
    pageBuilder: (_, _) => NoTransitionPage(child: child),
  );

  return GoRouter(
    initialLocation: '/',
    refreshListenable: session,
    // Everything but the first screen belongs to a learner.
    redirect: (_, state) {
      ErrorLog.screen(state.uri.toString());
      return session.profile == null && state.uri.path != '/' ? '/' : null;
    },
    errorBuilder: (context, _) => Scaffold(
      body: EmptyState(
        image: 'error',
        title: 'This page does not exist',
        action: OutlinedButton(
          onPressed: () => context.go('/landing'),
          child: const Text('Back to home'),
        ),
      ),
    ),
    routes: [
      tab('/', const ProfilesScreen()),
      page('/assessment', AssessmentScreen.assessment),
      page('/exam', AssessmentScreen.exam),
      ShellRoute(
        pageBuilder: (_, state, child) => NoTransitionPage(
          child: AppShell(location: state.uri.path, child: child),
        ),
        routes: [
          tab('/landing', const LandingScreen()),
          tab('/home', const HomeScreen()),
          tab('/progress', const ProgressScreen()),
          tab('/search', const SearchScreen()),
          GoRoute(
            path: '/updates',
            pageBuilder: (_, state) => NoTransitionPage(
              child: ContentUpdateScreen(
                autoDownload: state.uri.queryParameters['download'] == '1',
              ),
            ),
          ),
          tab('/settings', const SettingsScreen()),
          tab('/labs', const LabsScreen()),
          page('/lab', LabScreen.new),
          page('/subject', SubjectScreen.new),
          page('/lesson', LessonScreen.new),
          page('/results', ResultsScreen.new),
        ],
      ),
    ],
  );
}
