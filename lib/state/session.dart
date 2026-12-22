import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/data/content_repository.dart';
import '/data/learner_store.dart';
import '/data/models.dart';

/// Who is learning, which grade they're in, and how far they've got.
class Session extends ChangeNotifier {
  Session._(
    this.content,
    this._store,
    this._prefs,
    this.subjects,
    this._profiles,
  );

  static const _profilesKey = 'ff_users'; // kept from earlier versions

  static Future<Session> load(
    ContentRepository content,
    LearnerStore store,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final profiles = <Profile>[];
    for (final json in prefs.getStringList(_profilesKey) ?? const <String>[]) {
      try {
        profiles.add(Profile.fromJson(jsonDecode(json)));
      } on FormatException {
        debugPrint('Skipping an unreadable profile');
      }
    }
    return Session._(content, store, prefs, await content.subjects(), profiles);
  }

  final ContentRepository content;
  final LearnerStore _store;
  final SharedPreferences _prefs;

  /// Every subject in every grade.
  final List<Subject> subjects;

  late final List<Grade> grades = {
    for (final s in subjects) s.gradeId: Grade(s.gradeId, s.gradeName),
  }.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  final List<Profile> _profiles;
  List<Profile> get profiles => List.unmodifiable(_profiles);

  Profile? _profile;
  Profile? get profile => _profile;

  late int _gradeId = grades.first.id;
  int get gradeId => _gradeId;
  Grade get grade => grades.firstWhere((g) => g.id == _gradeId);
  List<Subject> get gradeSubjects =>
      subjects.where((s) => s.gradeId == _gradeId).toList();

  Map<int, LessonProgress> _progress = {};
  List<Attempt> _attempts = [];

  /// Newest first.
  List<Attempt> get attempts => List.unmodifiable(_attempts);

  Subject subject(int syllabusId) =>
      subjects.firstWhere((s) => s.syllabusId == syllabusId);

  Future<Profile> addProfile(String name) async {
    final profile = Profile(name.trim(), DateTime.now());
    _profiles.add(profile);
    await _saveProfiles();
    notifyListeners();
    return profile;
  }

  Future<void> removeProfile(Profile profile) async {
    _profiles.remove(profile);
    if (_profile == profile) _profile = null;
    await _saveProfiles();
    await _prefs.remove('grade_${profile.id}');
    await _store.deleteProfile(profile.id);
    notifyListeners();
  }

  Future<void> _saveProfiles() => _prefs.setStringList(_profilesKey, [
    for (final p in _profiles) jsonEncode(p),
  ]);

  Future<void> signIn(Profile profile) async {
    _progress = await _store.progress(profile.id);
    _attempts = await _store.attempts(profile.id);
    final saved = _prefs.getInt('grade_${profile.id}');
    _gradeId = grades.any((g) => g.id == saved) ? saved! : grades.first.id;
    _profile = profile;
    notifyListeners();
  }

  void signOut() {
    _profile = null;
    notifyListeners();
  }

  void setGrade(int gradeId) {
    _gradeId = gradeId;
    _prefs.setInt('grade_${_profile!.id}', gradeId);
    notifyListeners();
  }

  LessonProgress? lessonProgress(int lessonId) => _progress[lessonId];

  /// Lessons published in the content in use. A lesson taken down on the
  /// website disappears from the next update, but its progress is kept here
  /// and counts again if it is published again.
  late final Set<int> _published = {for (final s in subjects) ...s.lessonIds};

  int get lessonsCompleted => _progress.values
      .where((p) => p.isComplete && _published.contains(p.lessonId))
      .length;

  int completedIn(Subject subject) => subject.lessonIds
      .where((id) => _progress[id]?.isComplete ?? false)
      .length;

  /// Lessons started but not finished, most recent first.
  List<LessonProgress> get unfinished =>
      _progress.values
          .where((p) => !p.isComplete && _published.contains(p.lessonId))
          .toList()
        ..sort((a, b) => b.updated.compareTo(a.updated));

  /// Average of the best result in each assessment or exam taken.
  double? get averageScore {
    if (_attempts.isEmpty) return null;
    final best = <String, double>{};
    for (final a in _attempts) {
      final key = '${a.assessmentId ?? 'exam ${a.syllabusId}'}';
      if (a.percent >= (best[key] ?? 0)) best[key] = a.percent;
    }
    return best.values.reduce((a, b) => a + b) / best.length;
  }

  Attempt? bestAttempt(int assessmentId) {
    Attempt? best;
    for (final a in _attempts.where((a) => a.assessmentId == assessmentId)) {
      if (best == null || a.percent > best.percent) best = a;
    }
    return best;
  }

  /// Records that the learner reached [phaseIndex]. Going back never loses
  /// progress, but is remembered as the place to resume.
  Future<void> reachPhase(Lesson lesson, int phaseIndex) async {
    final profile = _profile;
    if (profile == null) return;
    final reached = ((phaseIndex + 1) / lesson.phases.length * 100).round();
    final before = _progress[lesson.id]?.percent ?? 0;
    final progress = LessonProgress(
      lesson.id,
      lesson.phases[phaseIndex].id,
      reached > before ? reached : before,
      DateTime.now(),
    );
    _progress[lesson.id] = progress;
    notifyListeners();
    await _store.saveProgress(profile.id, progress);
  }

  Future<int> saveAttempt(Attempt attempt) async {
    final id = await _store.addAttempt(_profile!.id, attempt);
    _attempts = await _store.attempts(_profile!.id);
    notifyListeners();
    return id;
  }

  Future<Attempt?> attempt(int id) => _store.attempt(id);
}
