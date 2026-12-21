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
    this.practicalTip = '',
    this.activityImage = '',
    this.activitySelections,
    this.activityImages,
  });

  final String html;
  final String mediaType;
  final String mediaUrl;
  final String name;

  /// Where [html] goes relative to the media: top, bottom, left or right.
  final String textPosition;

  /// Interactive lesson activity fields from a practical activity text row.
  final String practicalTip;
  final String activityImage;
  final Object? activitySelections;
  final Object? activityImages;

  bool get hasMedia => mediaUrl.isNotEmpty;
  bool get hasPracticalActivity =>
      activityImage.isNotEmpty && activitySelections != null;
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
    this.selections,
    this.mainImage = '',
    this.images,
    this.blanksAnyOrder = false,
    this.legacyBlanks = false,
  });

  factory Question.fromRow(Map<String, Object?> row) {
    final blanks = {
      for (final a in _list(row['answers']).whereType<Map>())
        if (a['content'] is Map && _id(a['content']['id']) != null)
          _id(a['content']['id'])!: '${a['content']['word'] ?? ''}',
    };
    final type = normalizeQuestionType('${row['question_type']}');
    final correct = _decodeJson(row['correct_answer']);
    final legacyAnswers = _list(row['answers']).whereType<String>().toList();
    final legacyBlanks = legacyAnswers.isNotEmpty
        ? legacyAnswers
        : _list(correct).isNotEmpty
        ? _list(correct)
        : correct == null
        ? <Object?>[]
        : [correct];
    return Question(
      id: _id(row['question_id']) ?? 0,
      type: type,
      text: row['question_text'] as String? ?? '',
      options: _list(
        row['options'],
      ).map(_optionText).where((s) => s.isNotEmpty).toList(),
      correctAnswer: correct == null
          ? null
          : correct is List || correct is Map
          ? (type == 'multiplechoice' || type == 'trueorfalse'
                ? _optionText(_list(correct).firstOrNull)
                : jsonEncode(correct))
          : '$correct',
      words: [
        for (final w in _list(row['words']).whereType<Map>())
          if (_id(w['id']) != null)
            BlankWord(
              _id(w['id'])!,
              '${w['word'] ?? ''}',
              blanks.containsKey(_id(w['id'])),
              correct: blanks[_id(w['id'])],
            ),
        if (type == 'fillintheblanksnew' && _list(row['words']).isEmpty)
          if (blanks.isNotEmpty)
            for (final entry in blanks.entries)
              BlankWord(entry.key, '', true, correct: entry.value)
          else
            for (final entry in legacyBlanks.indexed)
              BlankWord(entry.$1, '', true, correct: _optionText(entry.$2)),
      ],
      hint: row['hint'] as String? ?? '',
      selections: _decodeJson(row['selections']),
      mainImage: row['main_image'] as String? ?? '',
      images: _decodeJson(row['images']),
      blanksAnyOrder:
          row['blanks_any_order'] == true ||
          row['blanks_any_order'] == 1 ||
          row['blanks_any_order'] == '1',
      legacyBlanks: type == 'fillintheblanksnew' && _list(row['words']).isEmpty,
    );
  }

  final int id;

  /// multiplechoice, trueorfalse, shortanswer, checklist or fillintheblanksnew.
  final String type;
  final String text;
  final List<String> options;

  /// HTML, or for a checklist a JSON list of HTML.
  final String? correctAnswer;

  /// A short-answer question may accept several equivalent answers.
  List<String> get acceptedAnswers {
    final answers = _list(correctAnswer).whereType<String>().toList();
    if (type == 'shortanswer' && answers.isNotEmpty) return answers;
    return correctAnswer == null ? const [] : [correctAnswer!];
  }

  /// The sentence of a fill-in-the-blank question.
  final List<BlankWord> words;
  final String hint;

  /// Drag-and-drop puzzle geometry and its uploaded background image.
  final Object? selections;
  final String mainImage;
  final Object? images;
  final bool blanksAnyOrder;
  final bool legacyBlanks;

  Iterable<BlankWord> get blanks => words.where((w) => w.isBlank);
  List<String> get correctOptions => _list(correctAnswer).isNotEmpty
      ? _list(correctAnswer).map(_optionText).toList()
      : (correctAnswer?.trim().isNotEmpty == true ? [correctAnswer!] : []);
}

class BlankWord {
  const BlankWord(this.id, this.word, this.isBlank, {String? correct})
    : correct = correct ?? word;

  final int id;
  final String word;
  final bool isBlank;
  final String correct;
}

List<dynamic> _list(Object? json) {
  final value = _decodeJson(json);
  return value is List
      ? value
      : value is Map
      ? value.values.toList()
      : const [];
}

int? _id(Object? value) => value is int ? value : int.tryParse('$value');
String _optionText(Object? value) => value is Map
    ? '${value['text'] ?? value['option_text'] ?? value['content'] ?? ''}'
    : value == null
    ? ''
    : '$value';

String normalizeQuestionType(String type) =>
    const {
      'multiple_choice': 'multiplechoice',
      'multiple-choice': 'multiplechoice',
      'single': 'multiplechoice',
      'true_false': 'trueorfalse',
      'true_or_false': 'trueorfalse',
      'true/false': 'trueorfalse',
      'true-false': 'trueorfalse',
      'short_answer': 'shortanswer',
      'text': 'shortanswer',
      'check_list': 'checklist',
      'multi_select': 'checklist',
      'multiple_select': 'checklist',
      'multiple-select': 'checklist',
      'fillintheblank': 'fillintheblanksnew',
      'fill_in_the_blank': 'fillintheblanksnew',
      'fill_in_blanks_new': 'fillintheblanksnew',
      'drag_and_drop': 'draganddrop',
      'dragdrop': 'draganddrop',
    }[type.trim().toLowerCase()] ??
    type.trim().toLowerCase();

Object? _decodeJson(Object? value) {
  if (value is! String || value.isEmpty) return value;
  try {
    final decoded = jsonDecode(value);
    if (decoded is String && decoded != value) {
      try {
        return jsonDecode(decoded);
      } on FormatException {
        return decoded;
      }
    }
    return decoded;
  } on FormatException {
    return value;
  }
}

class DragDropRegion {
  const DragDropRegion(this.x, this.y, this.width, this.height);

  final double x;
  final double y;
  final double width;
  final double height;
}

class DragDropLayout {
  const DragDropLayout({
    required this.canvasWidth,
    required this.canvasHeight,
    required this.regions,
  });

  final double canvasWidth;
  final double canvasHeight;
  final List<DragDropRegion> regions;

  factory DragDropLayout.parse(
    Object? raw, {
    double defaultWidth = 600,
    double defaultHeight = 600,
  }) {
    var parsed = _decodeJson(raw);
    var width = defaultWidth;
    var height = defaultHeight;
    Object? rawRegions;
    if (parsed is List) {
      rawRegions = parsed;
    } else if (parsed is Map) {
      width = _number(parsed['canvasW']) ?? defaultWidth;
      height = _number(parsed['canvasH']) ?? defaultHeight;
      rawRegions = parsed['rects'];
    }
    final regions = <DragDropRegion>[];
    if (rawRegions is List) {
      for (final item in rawRegions) {
        if (item is! Map) continue;
        final x = _number(item['x']);
        final y = _number(item['y']);
        final rawW = _number(item['width']);
        final rawH = _number(item['height']);
        if (x == null || y == null || rawW == null || rawH == null) continue;
        regions.add(
          DragDropRegion(
            rawW < 0 ? x + rawW : x,
            rawH < 0 ? y + rawH : y,
            rawW.abs(),
            rawH.abs(),
          ),
        );
      }
    }
    return DragDropLayout(
      canvasWidth: width > 0 ? width : defaultWidth,
      canvasHeight: height > 0 ? height : defaultHeight,
      regions: regions,
    );
  }
}

double? _number(Object? value) => switch (value) {
  num n => n.toDouble(),
  String s => double.tryParse(s),
  _ => null,
};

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
