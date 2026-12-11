import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'models.dart';

/// Each learner's progress and results, kept apart from the content database
/// so that updating the content never touches them.
///
/// Ids are the platform's own, so this can be synced to it later.
class LearnerStore {
  LearnerStore(this._db);

  final Database _db;

  static Future<LearnerStore> open(String path) async => LearnerStore(
    await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
              CREATE TABLE lesson_progress (
                profile_id INTEGER NOT NULL,
                lesson_id INTEGER NOT NULL,
                lesson_phase_id INTEGER NOT NULL,
                progress INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (profile_id, lesson_id))''');
          await db.execute('''
              CREATE TABLE attempts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                profile_id INTEGER NOT NULL,
                assessment_id INTEGER,
                syllabus_id INTEGER,
                title TEXT NOT NULL,
                earned INTEGER NOT NULL,
                out_of INTEGER NOT NULL,
                answers TEXT NOT NULL,
                taken_at INTEGER NOT NULL)''');
          await db.execute(
            'CREATE INDEX idx_attempts_profile '
            'ON attempts(profile_id, taken_at)',
          );
        },
      ),
    ),
  );

  Future<void> close() => _db.close();

  Future<Map<int, LessonProgress>> progress(int profileId) async => {
    for (final r in await _db.query(
      'lesson_progress',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    ))
      r['lesson_id'] as int: LessonProgress(
        r['lesson_id'] as int,
        r['lesson_phase_id'] as int,
        r['progress'] as int,
        DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      ),
  };

  Future<void> saveProgress(int profileId, LessonProgress p) =>
      _db.insert('lesson_progress', {
        'profile_id': profileId,
        'lesson_id': p.lessonId,
        'lesson_phase_id': p.phaseId,
        'progress': p.percent,
        'updated_at': p.updated.millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Newest first, without the answers.
  Future<List<Attempt>> attempts(int profileId) async => [
    for (final r in await _db.query(
      'attempts',
      columns: [
        'id', 'assessment_id', 'syllabus_id', 'title', 'earned', //
        'out_of', 'taken_at',
      ],
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'taken_at DESC',
    ))
      _attempt(r),
  ];

  Future<Attempt?> attempt(int id) async {
    final rows = await _db.query('attempts', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _attempt(rows.single);
  }

  Future<int> addAttempt(int profileId, Attempt a) => _db.insert('attempts', {
    'profile_id': profileId,
    'assessment_id': a.assessmentId,
    'syllabus_id': a.syllabusId,
    'title': a.title,
    'earned': a.earned,
    'out_of': a.outOf,
    'answers': jsonEncode(a.answers),
    'taken_at': a.taken.millisecondsSinceEpoch,
  });

  Future<void> deleteProfile(int profileId) async {
    for (final table in const ['lesson_progress', 'attempts']) {
      await _db.delete(table, where: 'profile_id = ?', whereArgs: [profileId]);
    }
  }

  Attempt _attempt(Map<String, Object?> r) => Attempt(
    id: r['id'] as int,
    assessmentId: r['assessment_id'] as int?,
    syllabusId: r['syllabus_id'] as int?,
    title: r['title'] as String,
    earned: r['earned'] as int,
    outOf: r['out_of'] as int,
    taken: DateTime.fromMillisecondsSinceEpoch(r['taken_at'] as int),
    answers: [
      if (r['answers'] case final String json)
        for (final a in jsonDecode(json) as List)
          MarkedAnswer.fromJson(a as Map<String, dynamic>),
    ],
  );
}
