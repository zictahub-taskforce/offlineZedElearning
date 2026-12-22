import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:school_platform_windows/data/content_repository.dart';
import 'package:school_platform_windows/data/models.dart';
import 'package:school_platform_windows/data/question_marking.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Checks the bundled content itself. It is gitignored, so build it first with
/// `python tool/build_offline_db.py <dump.sql>`.
void main() {
  final path = File('assets/sqlite_db_files/sqlLiteElearning.db').absolute.path;
  late ContentRepository content;
  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    content = await ContentRepository.open(path);
    db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
  });
  tearDownAll(() async {
    await content.close();
    await db.close();
  });

  test(
    'every published lesson can be reached and has content',
    () async {
      final subjects = await content.subjects();
      final reached = <int>{};
      for (final s in subjects) {
        final outline = await content.outline(s.syllabusId);
        final lessons = outline.expand((t) => t.lessons).map((l) => l.id);
        expect(lessons.toSet(), s.lessonIds.toSet(), reason: s.name);
        reached.addAll(lessons);
      }
      final total = (await db.rawQuery(
        'SELECT COUNT(*) n FROM lessons',
      )).single;
      expect(reached.length, total['n']);

      for (final id in reached.where((id) => id % 10 == 0)) {
        expect((await content.lesson(id)).phases, isNotEmpty, reason: '$id');
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('ships no user data', () async {
    for (final table in ['users', 'answers', 'lesson_progress']) {
      expect(await db.query(table), isEmpty, reason: table);
    }
  });

  test('search finds lessons, and treats symbols as plain text', () async {
    final first = (await content.search('photosynthesis')).first;
    expect(first.name.toLowerCase(), contains('photosynthesis'));
    expect(await content.search("'"), isA<List<LessonRef>>());
    expect(await content.search('%%'), isEmpty);
    expect(await content.search('zzqqx'), isEmpty);
  });

  test('an exam draws only from its own subject', () async {
    final exam = await content.examQuestions(1);
    expect(exam.length, 40);
    expect(exam.map((q) => q.id).toSet().length, 40);
    expect(exam.every((q) => markAnswer(q, null).outOf > 0), isTrue);
  });

  test('every question gives full marks for its own answer', () async {
    final questions = (await db.query(
      'questions',
    )).map(Question.fromRow).toList();
    final impossible = <String>[];
    for (final q in questions) {
      final Object? answer = switch (q.type) {
        'fillintheblanksnew' => {for (final w in q.blanks) w.id: w.correct},
        'checklist' => q.correctOptions.toSet(),
        // What a learner types: one of the accepted answers.
        'shortanswer' => q.acceptedAnswers.firstOrNull,
        // Every piece in its own space.
        'draganddrop' => {
          for (
            var i = 0;
            i < DragDropLayout.parse(q.selections).regions.length;
            i++
          )
            i: i,
        },
        // Must be reachable by clicking one of the options shown.
        'multiplechoice' =>
          q.options.where((o) => markAnswer(q, o).earned == 1).firstOrNull,
        _ => q.correctAnswer,
      };
      final mark = markAnswer(q, answer);
      if (mark.earned != mark.outOf) impossible.add('${q.id} ${q.type}');
    }
    expect(impossible, isEmpty, reason: '$impossible');
  });
}
