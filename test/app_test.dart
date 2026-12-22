import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:school_platform_windows/data/content_repository.dart';
import 'package:school_platform_windows/data/learner_store.dart';
import 'package:school_platform_windows/data/models.dart';
import 'package:school_platform_windows/data/question_marking.dart';
import 'package:school_platform_windows/main.dart';
import 'package:school_platform_windows/state/session.dart';
import 'package:school_platform_windows/state/update_checker.dart';
import 'package:school_platform_windows/widgets/question_input.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Uses the real app and bundled content, with learner data kept in memory.
///
/// Set ZED_SHOTS to a folder to save screenshots, and ZED_LESSON_STEP=1 to open
/// every lesson instead of a sample.
void main() {
  final shots = Platform.environment['ZED_SHOTS'];
  final step = int.parse(Platform.environment['ZED_LESSON_STEP'] ?? '60');
  late Session session;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    final figtree = FontLoader('Figtree');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      figtree.addFont(rootBundle.load('assets/fonts/Figtree-$w.ttf'));
    }
    await figtree.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    session = await Session.load(
      await ContentRepository.open(
        File('assets/sqlite_db_files/sqlLiteElearning.db').absolute.path,
      ),
      await LearnerStore.open(inMemoryDatabasePath),
    );
  });

  /// Lets real database work finish, then draws.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(1366, 768),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(child: OfflineApp(session, updates: UpdateChecker())),
    );
    await settle(tester);
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.runAsync(
      () async => session.signIn(
        session.profiles.firstOrNull ??
            await session.addProfile('Chanda Mwila'),
      ),
    );
    await settle(tester);
  }

  Future<void> go(WidgetTester tester, String path) async {
    tester.element(find.byType(Scaffold).first).go(path);
    await settle(tester);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots == null) return;
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e, onError: (_, _) {});
      }
    });
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('a learner signs up, studies, is assessed and sees progress', (
    tester,
  ) async {
    await start(tester);
    await shot(tester, '1_welcome');
    await tester.tap(find.widgetWithText(FilledButton, 'Start learning'));
    await settle(tester);
    expect(find.text('Enter your name to continue'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Chanda Mwila');
    await tester.tap(find.widgetWithText(FilledButton, 'Start learning'));
    await settle(tester);
    expect(find.textContaining(', Chanda'), findsOneWidget);
    expect(find.text('PICK YOUR GRADE'), findsOneWidget);
    await shot(tester, '2_landing');

    final physics = session.gradeSubjects.firstWhere(
      (subject) => subject.name == 'Physics',
    );
    // The complete published subject list can extend below the sidebar fold.
    // Open the subject route directly so this flow does not depend on the
    // current window height or which sidebar items have been built lazily.
    await go(tester, '/subject/${physics.syllabusId}');
    await settle(tester);
    await shot(tester, '3_subject');

    // Work through a whole lesson.
    final lesson = (await tester.runAsync(() async {
      final topic = (await session.content.outline(
        session.gradeSubjects.firstWhere((s) => s.name == 'Physics').syllabusId,
      )).first;
      return session.content.lesson(topic.lessons.first.id);
    }))!;
    await go(tester, '/lesson/${lesson.id}');
    for (var i = 1; i < lesson.phases.length; i++) {
      await shot(tester, '4_lesson_$i');
      await tester.tap(
        find.widgetWithText(FilledButton, 'Next: ${lesson.phases[i].name}'),
      );
      await settle(tester);
    }
    expect(session.lessonProgress(lesson.id)!.isComplete, isTrue);
    await shot(tester, '4_lesson_last');

    // Answer everything correctly.
    await tester.tap(find.text('Take the assessment'));
    await settle(tester);
    while (true) {
      final input = tester.widget<QuestionInput>(find.byType(QuestionInput));
      final q = input.question;
      input.onChanged(switch (q.type) {
        'multiplechoice' => q.options.firstWhere(
          (o) => markAnswer(q, o).earned == 1,
        ),
        'trueorfalse' => q.correctAnswer == 'true' ? 'True' : 'False',
        'checklist' => q.correctOptions.toSet(),
        'fillintheblanksnew' => {for (final w in q.blanks) w.id: w.word},
        _ => q.correctAnswer,
      });
      await tester.pump();
      await shot(tester, '5_question_${q.type}');
      final next = find.text('Next question');
      if (next.evaluate().isEmpty) break;
      await tester.ensureVisible(next);
      await tester.tap(next);
      await settle(tester);
    }
    await tester.ensureVisible(find.text('Submit answers'));
    await tester.tap(find.text('Submit answers'));
    await settle(tester);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Incorrect'), findsNothing);
    await shot(tester, '6_results');

    await go(tester, '/progress');
    expect(find.text('Average best score'), findsOneWidget);
    await shot(tester, '7_progress');

    await go(tester, '/search');
    await tester.enterText(find.byType(TextField).last, 'photosynthesis');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(find.textContaining('hotosynthesis'), findsWidgets);
    await shot(tester, '8_search');
  });

  testWidgets('progress survives signing out, and is private to the learner', (
    tester,
  ) async {
    await start(tester);
    final chanda = session.profiles.single;
    await tester.runAsync(() => session.signIn(chanda));
    expect(session.lessonsCompleted, 1);
    expect(session.attempts, hasLength(1));

    final other = (await tester.runAsync(() => session.addProfile('Other')))!;
    await tester.runAsync(() => session.signIn(other));
    expect(session.lessonsCompleted, 0);
    await tester.runAsync(() => session.removeProfile(other));

    await tester.runAsync(() => session.signIn(chanda));
    expect(session.lessonsCompleted, 1);
  });

  testWidgets('lesson rows show saved progress as a percentage and bar', (
    tester,
  ) async {
    await start(tester);
    final profile = (await tester.runAsync(
      () => session.addProfile('Progress list learner'),
    ))!;
    await tester.runAsync(() => session.signIn(profile));
    final subject = session.gradeSubjects.first;
    final topic = (await tester.runAsync(
      () => session.content.outline(subject.syllabusId),
    ))!.first;
    final lessonRef = topic.lessons.first;
    final lesson = (await tester.runAsync(
      () => session.content.lesson(lessonRef.id),
    ))!;

    await go(tester, '/subject/${subject.syllabusId}');
    final row = find
        .ancestor(
          of: find.text(lessonRef.name).first,
          matching: find.byType(ListTile),
        )
        .first;
    expect(
      find.descendant(of: row, matching: find.text('0% complete')),
      findsOneWidget,
    );

    await tester.runAsync(() => session.reachPhase(lesson, 0));
    await tester.pump();
    final percent = session.lessonProgress(lesson.id)!.percent;
    expect(
      find.descendant(of: row, matching: find.text('$percent% complete')),
      findsOneWidget,
    );
    final bar = tester.widget<LinearProgressIndicator>(
      find.descendant(of: row, matching: find.byType(LinearProgressIndicator)),
    );
    expect(bar.value, percent / 100);

    await tester.runAsync(() async {
      session.signOut();
      await session.removeProfile(profile);
    });
  });

  testWidgets('an exam keeps its questions while being answered', (
    tester,
  ) async {
    await start(tester);
    await signIn(tester);
    await go(tester, '/exam/1');
    QuestionInput input() => tester.widget(find.byType(QuestionInput));
    final before = input().question.id;
    input().onChanged('x');
    await settle(tester);
    expect(input().question.id, before);
    await shot(tester, '9_exam');
  });

  testWidgets('every kind of question can be answered on screen', (
    tester,
  ) async {
    Object? answer;
    Future<void> show(Question q) async {
      answer = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (_, setState) => QuestionInput(
                  key: ValueKey(q),
                  question: q,
                  answer: answer,
                  onChanged: (a) => setState(() => answer = a),
                ),
              ),
            ),
          ),
        ),
      );
    }

    await show(
      Question(
        id: 1,
        type: 'multiplechoice',
        text: '',
        options: ['<p>One</p>', '<p>Two</p>'],
      ),
    );
    expect(find.byType(InkWell), findsNWidgets(2));
    await tester.tap(find.byType(InkWell).last);
    expect(answer, '<p>Two</p>');

    await show(Question(id: 4, type: 'trueorfalse', text: ''));
    await tester.tap(find.byType(InkWell).first);
    expect(answer, 'True');

    await show(Question(id: 5, type: 'shortanswer', text: ''));
    await tester.enterText(find.byType(TextField), 'My answer');
    expect(answer, 'My answer');

    await show(
      Question(
        id: 2,
        type: 'checklist',
        text: '',
        options: ['a', 'b', 'c'],
        correctAnswer: '["a","c"]',
      ),
    );
    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    await tester.tap(find.byType(InkWell).last);
    expect(answer, {'a', 'c'});
    await tester.pump();
    await tester.tap(find.byType(InkWell).at(1));
    expect(answer, {'a', 'c'}); // Selection limit matches the web and mobile.

    await show(
      Question(
        id: 3,
        type: 'fillintheblanksnew',
        text: '',
        words: const [
          BlankWord(1, 'Plants', true),
          BlankWord(2, 'need', false),
          BlankWord(3, 'water', true),
        ],
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'Plants');
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'water');
    expect(answer, {1: 'Plants', 3: 'water'});

    await show(
      Question(
        id: 6,
        type: 'draganddrop',
        text: '',
        selections: const {
          'canvasW': 200,
          'canvasH': 100,
          'rects': [
            {'x': 10, 'y': 10, 'width': 50, 'height': 40},
            {'x': 120, 'y': 10, 'width': 50, 'height': 40},
          ],
        },
      ),
    );
    expect(find.byKey(const ValueKey('dragdrop-piece-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('dragdrop-region-0')), findsOneWidget);
    await tester.dragFrom(
      tester.getCenter(find.byKey(const ValueKey('dragdrop-piece-0'))),
      tester.getCenter(find.byKey(const ValueKey('dragdrop-region-0'))) -
          tester.getCenter(find.byKey(const ValueKey('dragdrop-piece-0'))),
    );
    await tester.pumpAndSettle();
    expect(answer, {0: 0});
    expect(
      find.byKey(const ValueKey('dragdrop-placed-piece-0')),
      findsOneWidget,
    );
    await tester.dragFrom(
      tester.getCenter(find.byKey(const ValueKey('dragdrop-placed-piece-0'))),
      tester.getCenter(find.byKey(const ValueKey('dragdrop-region-1'))) -
          tester.getCenter(
            find.byKey(const ValueKey('dragdrop-placed-piece-0')),
          ),
    );
    await tester.pumpAndSettle();
    expect(answer, {1: 0});
    await tester.tap(find.text('Reset pieces'));
    await tester.pumpAndSettle();
    expect(answer, isEmpty);
    expect(find.byKey(const ValueKey('dragdrop-piece-0')), findsOneWidget);
  });

  testWidgets('screens fit a narrow window', (tester) async {
    await start(tester, size: const Size(760, 560));
    await signIn(tester);
    for (final path in ['/home', '/subject/1', '/progress', '/exam/1']) {
      await go(tester, path);
      expect(tester.takeException(), isNull, reason: path);
      await shot(tester, 'narrow${path.replaceAll('/', '_')}');
    }
  });

  testWidgets(
    'lessons from across the content display without errors',
    (tester) async {
      await start(tester);
      await signIn(tester);
      final ids = session.subjects.expand((s) => s.lessonIds).toList()..sort();
      final broken = <String, int>{};
      for (var i = 0; i < ids.length; i += step) {
        await go(tester, '/lesson/${ids[i]}');
        final lesson = (await tester.runAsync(
          () => session.content.lesson(ids[i]),
        ))!;
        for (final p in lesson.phases) {
          final tab = find.widgetWithText(ChoiceChip, p.name);
          await tester.ensureVisible(tab);
          await tester.tap(tab);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          for (Object? e; (e = tester.takeException()) != null;) {
            broken['lesson ${ids[i]} ${p.name}: ${'$e'.split('\n').first}'] = i;
          }
        }
      }
      await settle(tester); // let the last progress save finish
      expect(broken.keys, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 60)),
  );
}
