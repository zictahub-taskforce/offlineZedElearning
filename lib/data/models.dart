import 'dart:convert';

class Grade {
  const Grade(this.id, this.name);

  final int id;
  final String name;
}

/// A subject as taught in one grade. The platform calls this a syllabus.
class Subject {
  const Subject({
    required this.syllabusId,
    required this.gradeId,
    required this.gradeName,
    required this.name,
    required this.lessonIds,
    required this.assessmentCount,
  });

  final int syllabusId;
  final int gradeId;
  final String gradeName;
  final String name;
  final List<int> lessonIds;
  final int assessmentCount;
}

class Topic {
  Topic(this.id, this.name);

  final int id;
  final String name;
  final List<Subtopic> subtopics = [];

  Iterable<LessonRef> get lessons => subtopics.expand((s) => s.lessons);
}

class Subtopic {
  Subtopic(this.id, this.name);

  final int id;
  final String name;
  final List<LessonRef> lessons = [];
}

class LessonRef {
  const LessonRef(this.id, this.name, {this.context = '', this.assessmentId});

  final int id;
  final String name;

  /// Where the lesson sits, e.g. "Grade 10 · Physics · Measurement".
  final String context;
  final int? assessmentId;
}

class Lesson {
  const Lesson({
    required this.id,
    required this.name,
    required this.syllabusId,
    required this.gradeId,
    required this.subjectName,
    required this.topicName,
    required this.phases,
    required this.assessments,
    this.previous,
    this.next,
  });

  final int id;
  final String name;
  final int syllabusId;
  final int gradeId;
  final String subjectName;
  final String topicName;
  final List<LessonPhase> phases;
  final List<AssessmentRef> assessments;
  final LessonRef? previous;
  final LessonRef? next;
}

class AssessmentRef {
  const AssessmentRef(this.id, this.name);

  final int id;
  final String name;
}

/// One step of a lesson: Introduction, Summary and so on.
class LessonPhase {
  LessonPhase(this.id, this.name, this.tip);

  final int id;
  final String name;
  final String tip;
  final List<ContentBlock> blocks = [];
}

/// A piece of authored text, a media file, or a media file with text.
class ContentBlock {
  const ContentBlock({
    this.html = '',
    this.mediaType = '',
    this.mediaUrl = '',
    this.name = '',
    this.textPosition = 'bottom',
  });

  final String html;
  final String mediaType;
  final String mediaUrl;
  final String name;

  /// Where [html] goes relative to the media: top, bottom, left or right.
  final String textPosition;

  bool get hasMedia => mediaUrl.isNotEmpty;
  bool get isImage => mediaType.startsWith('image/');
  bool get isVideo => mediaType.startsWith('video/');
}

class Question {
  Question({
    required this.id,
    required this.type,
    required this.text,
    this.options = const [],
    this.correctAnswer,
    this.words = const [],
    this.hint = '',
  });

  factory Question.fromRow(Map<String, Object?> row) {
    final blanks = {
      for (final a in _list(row['answers'])) (a as Map)['content']['id'],
    };
    return Question(
      id: row['question_id'] as int,
      type: row['question_type'] as String,
      text: row['question_text'] as String? ?? '',
      options: _list(row['options']).whereType<String>().toList(),
      correctAnswer: row['correct_answer'] as String?,
      words: [
        for (final w in _list(row['words']).cast<Map>())
          BlankWord(w['id'] as int, '${w['word']}', blanks.contains(w['id'])),
      ],
      hint: row['hint'] as String? ?? '',
    );
  }

  final int id;

  /// multiplechoice, trueorfalse, shortanswer, checklist or fillintheblanksnew.
  final String type;
  final String text;
  final List<String> options;

  /// HTML, or for a checklist a JSON list of HTML.
  final String? correctAnswer;

  /// The sentence of a fill-in-the-blank question.
  final List<BlankWord> words;
  final String hint;

  Iterable<BlankWord> get blanks => words.where((w) => w.isBlank);
  List<String> get correctOptions =>
      _list(correctAnswer).whereType<String>().toList();
}

class BlankWord {
  const BlankWord(this.id, this.word, this.isBlank);

  final int id;
  final String word;
  final bool isBlank;
}

List<dynamic> _list(Object? json) {
  if (json is! String || json.isEmpty) return const [];
  try {
    final value = jsonDecode(json);
    return value is List ? value : const [];
  } on FormatException {
    return const [];
  }
}

class LessonProgress {
  const LessonProgress(this.lessonId, this.phaseId, this.percent, this.updated);

  final int lessonId;

  /// The phase last viewed, to resume from.
  final int phaseId;

  /// The furthest the learner has got.
  final int percent;
  final DateTime updated;

  bool get isComplete => percent >= 100;
}

/// One completed sitting of an assessment or practice exam.
class Attempt {
  const Attempt({
    this.id = 0,
    this.assessmentId,
    this.syllabusId,
    required this.title,
    required this.earned,
    required this.outOf,
    required this.taken,
    this.answers = const [],
  });

  final int id;

  /// Null for a practice exam, which covers a whole [syllabusId].
  final int? assessmentId;
  final int? syllabusId;
  final String title;
  final int earned;
  final int outOf;
  final DateTime taken;
  final List<MarkedAnswer> answers;

  double get percent => outOf == 0 ? 0 : earned / outOf * 100;
}

class MarkedAnswer {
  const MarkedAnswer({
    required this.question,
    required this.answer,
    required this.correct,
    required this.earned,
    required this.outOf,
  });

  MarkedAnswer.fromJson(Map<String, dynamic> json)
    : question = json['question'] as String,
      answer = json['answer'] as String,
      correct = json['correct'] as String,
      earned = json['earned'] as int,
      outOf = json['outOf'] as int;

  /// All three are HTML.
  final String question;
  final String answer;
  final String correct;
  final int earned;
  final int outOf;

  Map<String, dynamic> toJson() => {
    'question': question,
    'answer': answer,
    'correct': correct,
    'earned': earned,
    'outOf': outOf,
  };
}

class Profile {
  const Profile(this.name, this.created);

  /// Reads the format earlier versions saved, where the date may be a string.
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    json['userName'] as String? ?? '',
    DateTime.fromMillisecondsSinceEpoch(
      int.tryParse('${json['createdAt']}') ?? 0,
    ),
  );

  final String name;
  final DateTime created;

  /// Identifies this learner's progress and results on this computer.
  int get id => created.millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {'userName': name, 'createdAt': id};
}
