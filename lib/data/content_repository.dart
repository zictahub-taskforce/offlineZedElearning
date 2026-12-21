import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'models.dart';

/// Read-only access to the current online-published curriculum snapshot.
/// Content updates replace this database, so lessons unpublished online no
/// longer appear in offline subject, topic, search, or assessment queries.
class ContentRepository {
  ContentRepository(this._db);

  final Database _db;

  static Future<ContentRepository> open(String path) async {
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    return ContentRepository(db);
  }

  Future<void> close() => _db.close();

  /// Joins from a lesson (l) up to its grade (g).
  static const _upToGrade = '''
    JOIN outcomes o ON o.outcome_id = l.outcome_id
    JOIN subtopics st ON st.subtopic_id = o.subtopic_id
    JOIN topics t ON t.topic_id = st.topic_id
    JOIN syllabi sy ON sy.syllabus_id = t.syllabus_id
    JOIN subjects s ON s.subject_id = sy.subject_id
    JOIN grades g ON g.grade_id = sy.grade_id''';

  /// Teaching order. Many rows have no explicit order and fall back to id.
  static const _teachingOrder = '''
    t."order" IS NULL, t."order", t.topic_id,
    st."order" IS NULL, st."order", st.subtopic_id,
    o."order" IS NULL, o."order", o.outcome_id,
    l.lesson_order IS NULL, l.lesson_order, l.lesson_id''';

  /// Subjects that have lessons, across all grades.
  Future<List<Subject>> subjects() async {
    final rows = await _db.rawQuery('''
      SELECT sy.syllabus_id, g.grade_id, g.grade_name, s.subject_name,
             group_concat(l.lesson_id) AS lesson_ids,
             SUM((SELECT COUNT(DISTINCT la.assessment_id)
                  FROM lesson_phases lp
                  JOIN lesson_assessments la USING (lesson_phase_id)
                  WHERE lp.lesson_id = l.lesson_id)) AS assessments
      FROM lessons l $_upToGrade
      GROUP BY sy.syllabus_id
      ORDER BY g.grade_name, s.subject_name''');
    return [
      for (final r in rows)
        Subject(
          syllabusId: r['syllabus_id'] as int,
          gradeId: r['grade_id'] as int,
          gradeName: r['grade_name'] as String,
          name: r['subject_name'] as String,
          lessonIds: '${r['lesson_ids']}'.split(',').map(int.parse).toList(),
          assessmentCount: r['assessments'] as int,
        ),
    ];
  }

  Future<List<Topic>> outline(int syllabusId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT t.topic_id, t.topic_name, st.subtopic_id, st.subtopic_name,
             l.lesson_id, l.lesson_name,
             (SELECT MIN(la.assessment_id)
              FROM lesson_phases lp
              JOIN lesson_assessments la USING (lesson_phase_id)
              WHERE lp.lesson_id = l.lesson_id) AS assessment_id
      FROM lessons l $_upToGrade
      WHERE sy.syllabus_id = ?
      ORDER BY $_teachingOrder''',
      [syllabusId],
    );
    final topics = <Topic>[];
    for (final r in rows) {
      if (topics.isEmpty || topics.last.id != r['topic_id']) {
        topics.add(Topic(r['topic_id'] as int, r['topic_name'] as String));
      }
      final subtopics = topics.last.subtopics;
      if (subtopics.isEmpty || subtopics.last.id != r['subtopic_id']) {
        subtopics.add(
          Subtopic(r['subtopic_id'] as int, r['subtopic_name'] as String),
        );
      }
      subtopics.last.lessons.add(
        LessonRef(
          r['lesson_id'] as int,
          r['lesson_name'] as String? ?? 'Untitled lesson',
          assessmentId: r['assessment_id'] as int?,
        ),
      );
    }
    return topics;
  }

  Future<Lesson> lesson(int lessonId) async {
    final head = (await _db.rawQuery(
      '''
      SELECT l.lesson_name, sy.syllabus_id, g.grade_id, s.subject_name,
             t.topic_name
      FROM lessons l $_upToGrade WHERE l.lesson_id = ?''',
      [lessonId],
    )).single;

    final phases = <int, LessonPhase>{
      for (final r in await _db.rawQuery(
        '''
          SELECT lp.lesson_phase_id, lp.tip, pt.lesson_phase_types_name AS name
          FROM lesson_phases lp
          JOIN lesson_phase_types pt USING (lesson_phase_type_id)
          WHERE lp.lesson_id = ?
          ORDER BY lp.lesson_phase_type_id, lp.lesson_phase_id''',
        [lessonId],
      ))
        r['lesson_phase_id'] as int: LessonPhase(
          r['lesson_phase_id'] as int,
          r['name'] as String,
          r['tip'] as String? ?? '',
        ),
    };
    for (final r in await _db.rawQuery(
      '''
        SELECT lt.lesson_phase_id, x.text_content,
               x.practical_activity_tip, x.selections, x.main_image, x.images
        FROM lesson_texts lt JOIN texts x USING (text_id)
        JOIN lesson_phases lp USING (lesson_phase_id)
        WHERE lp.lesson_id = ?
          AND (COALESCE(x.text_content, '') <> '' OR COALESCE(x.main_image, '') <> '')
        ORDER BY lt.sort_order, lt.lesson_text_id''',
      [lessonId],
    )) {
      phases[r['lesson_phase_id']]!.blocks.add(
        ContentBlock(
          html: r['text_content'] as String? ?? '',
          practicalTip: r['practical_activity_tip'] as String? ?? '',
          activityImage: r['main_image'] as String? ?? '',
          activityImages: r['images'],
          activitySelections: r['selections'],
        ),
      );
    }
    for (final r in await _db.rawQuery(
      '''
        SELECT lf.lesson_phase_id, m.media_type, m.media_url, m.media_name,
               m.media_description, m.text_position
        FROM lesson_files lf JOIN media m USING (media_id)
        JOIN lesson_phases lp USING (lesson_phase_id)
        WHERE lp.lesson_id = ?
          AND (m.media_url <> '' OR m.media_description <> '')
        ORDER BY lf.sort_order, lf.lesson_file_id''',
      [lessonId],
    )) {
      final position = r['text_position'] as String? ?? '';
      phases[r['lesson_phase_id']]!.blocks.add(
        ContentBlock(
          html: r['media_description'] as String? ?? '',
          mediaType: r['media_type'] as String? ?? '',
          mediaUrl: r['media_url'] as String? ?? '',
          name: r['media_name'] as String? ?? '',
          textPosition: position.isEmpty ? 'bottom' : position,
        ),
      );
    }

    final assessments = await _db.rawQuery(
      '''
      SELECT DISTINCT a.assessment_id, a.assessment_name
      FROM assessments a
      JOIN lesson_assessments la USING (assessment_id)
      JOIN lesson_phases lp USING (lesson_phase_id)
      WHERE lp.lesson_id = ? ORDER BY a.assessment_order, a.assessment_id''',
      [lessonId],
    );

    final syllabusId = head['syllabus_id'] as int;
    final order = (await outline(syllabusId)).expand((t) => t.lessons).toList();
    final at = order.indexWhere((l) => l.id == lessonId);

    return Lesson(
      id: lessonId,
      name: head['lesson_name'] as String? ?? 'Untitled lesson',
      syllabusId: syllabusId,
      gradeId: head['grade_id'] as int,
      subjectName: head['subject_name'] as String,
      topicName: head['topic_name'] as String,
      phases: phases.values.where((p) => p.blocks.isNotEmpty).toList(),
      assessments: [
        for (final a in assessments)
          AssessmentRef(
            a['assessment_id'] as int,
            a['assessment_name'] as String,
          ),
      ],
      previous: at > 0 ? order[at - 1] : null,
      next: at < order.length - 1 ? order[at + 1] : null,
    );
  }

  Future<String> assessmentName(int assessmentId) async =>
      (await _db.query(
            'assessments',
            columns: ['assessment_name'],
            where: 'assessment_id = ?',
            whereArgs: [assessmentId],
          )).single['assessment_name']
          as String;

  Future<List<Question>> assessmentQuestions(int assessmentId) async => [
    for (final r in await _db.query(
      'questions',
      where: 'assessment_id = ?',
      whereArgs: [assessmentId],
      orderBy: 'question_order, question_id',
    ))
      Question.fromRow(r),
  ];

  /// A random selection of markable questions from the whole subject.
  Future<List<Question>> examQuestions(
    int syllabusId, {
    int count = 40,
  }) async => [
    for (final r in await _db.rawQuery(
      '''
            SELECT * FROM questions WHERE question_id IN (
              SELECT DISTINCT q.question_id
              FROM questions q
              JOIN lesson_assessments la USING (assessment_id)
              JOIN lesson_phases lp USING (lesson_phase_id)
              JOIN lessons l USING (lesson_id) $_upToGrade
              WHERE sy.syllabus_id = ? AND (q.correct_answer <> ''
                OR (q.question_type = 'draganddrop' AND q.selections IS NOT NULL)
                OR (q.question_type = 'fillintheblanksnew' AND q.answers IS NOT NULL)))
            ORDER BY random() LIMIT ?''',
      [syllabusId, count],
    ))
      Question.fromRow(r),
  ];

  /// Lessons whose name, topic or subtopic contains every word of [query].
  /// Matches on the lesson's own name come first, then the learner's grade.
  Future<List<LessonRef>> search(String query, {int? gradeId}) async {
    final words = query
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return const [];
    String like(String w) =>
        '%${w.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';
    final rows = await _db.rawQuery(
      '''
      SELECT l.lesson_id, l.lesson_name,
             g.grade_name || ' · ' || s.subject_name || ' · ' || t.topic_name
               AS context
      FROM lessons l $_upToGrade
      WHERE ${List.filled(words.length, r'''
        (l.lesson_name || ' ' || t.topic_name || ' ' || st.subtopic_name)
        LIKE ? ESCAPE '\'
      ''').join(' AND ')}
      ORDER BY l.lesson_name LIKE ? ESCAPE '\\' DESC, g.grade_id = ? DESC,
               g.grade_name, s.subject_name, $_teachingOrder
      LIMIT 100''',
      [...words.map(like), like(query.trim()), gradeId ?? -1],
    );
    return _refs(rows);
  }

  /// Lessons by id, in the order given.
  Future<List<LessonRef>> lessonsById(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final refs = _refs(
      await _db.rawQuery('''
      SELECT l.lesson_id, l.lesson_name,
             g.grade_name || ' · ' || s.subject_name || ' · ' || t.topic_name
               AS context
      FROM lessons l $_upToGrade
      WHERE l.lesson_id IN (${List.filled(ids.length, '?').join(',')})''', ids),
    );
    return refs..sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
  }

  List<LessonRef> _refs(List<Map<String, Object?>> rows) => [
    for (final r in rows)
      LessonRef(
        r['lesson_id'] as int,
        r['lesson_name'] as String? ?? 'Untitled lesson',
        context: r['context'] as String,
      ),
  ];
}
