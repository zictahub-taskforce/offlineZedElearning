import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:school_platform_windows/data/models.dart';
import 'package:school_platform_windows/data/question_marking.dart';

Question question(
  String type, {
  List<String>? options,
  String? correct,
  Object? words,
  Object? answers,
}) => Question.fromRow({
  'question_id': 1,
  'question_text': '<p>?</p>',
  'question_type': type,
  'options': options == null ? null : jsonEncode(options),
  'correct_answer': correct,
  'words': words == null ? null : jsonEncode(words),
  'answers': answers == null ? null : jsonEncode(answers),
});

int earned(Question q, Object? answer) => markAnswer(q, answer).earned;

void main() {
  test('legacy blank answer lists survive without a correct_answer field', () {
    final q = question('fill_in_the_blank', answers: ['water', 'air']);
    expect(q.blanks.length, 2);
    expect(earned(q, {0: 'Water', 1: 'Air'}), 2);
    expect(earned(q, {}), 0);
  });
  test(
    'true false accepts the web aliases and review resolves indexed options',
    () {
      for (final value in ['true', 't', '1', 'yes']) {
        expect(earned(question('trueorfalse', correct: value), 'True'), 1);
        expect(earned(question('trueorfalse', correct: value), 'False'), 0);
      }
      for (final value in ['false', 'f', '0', 'no']) {
        expect(earned(question('trueorfalse', correct: value), 'False'), 1);
      }
      expect(
        review(
          question(
            'multiplechoice',
            options: ['First', 'Second'],
            correct: '1',
          ),
          'First',
        ).correct,
        'Second',
      );
    },
  );
  test('web aliases and double encoded object options remain answerable', () {
    final q = Question.fromRow({
      'question_id': '3',
      'question_type': 'multiple-choice',
      'options': jsonEncode(
        jsonEncode({
          '0': {'text': 'First'},
          '1': {'option_text': 'Second'},
        }),
      ),
      'correct_answer': jsonEncode(['Second']),
    });
    expect(q.type, 'multiplechoice');
    expect(q.options, ['First', 'Second']);
    expect(earned(q, 'Second'), 1);
    for (final alias in ['true_or_false', 'true/false', 'true-false']) {
      expect(earned(question(alias, correct: '["True"]'), 'True'), 1);
    }
    expect(
      earned(
        question(
          'multi_select',
          options: ['First', 'Second', 'Third'],
          correct: '[0,2]',
        ),
        {'First', 'Third'},
      ),
      2,
    );
  });

  test(
    'blank marking uses authored answers and string IDs, with optional any order',
    () {
      final row = <String, Object?>{
        'question_id': 1,
        'question_type': 'fill_in_the_blank',
        'words': jsonEncode([
          {'id': '1', 'word': '___'},
          {'id': '2', 'word': '___'},
        ]),
        'answers': jsonEncode([
          {
            'content': {'id': 1, 'word': 'True'},
          },
          {
            'content': {'id': '2', 'word': 'False'},
          },
        ]),
      };
      final strict = Question.fromRow(row);
      expect(earned(strict, {1: 'true', 2: 'false'}), 2);
      expect(earned(strict, {1: 'false', 2: 'true'}), 0);
      expect(isQuestionAnswered(strict, {1: 'true'}), isFalse);
      final unordered = Question.fromRow({...row, 'blanks_any_order': 1});
      expect(earned(unordered, {'1': 'false', '2': 'true'}), 2);
      expect(earned(unordered, {1: 'true', 2: 'true'}), 1);
      expect(earned(unordered, {}), 0);
    },
  );

  test('legacy blanks without word objects still provide answer fields', () {
    final q = question('fillintheblank', correct: '["water","air"]');
    expect(q.legacyBlanks, isTrue);
    expect(q.blanks.length, 2);
    expect(earned(q, {0: 'water', 1: 'air'}), 2);
  });

  test('different image filename case is not scored as the same image', () {
    final q = question(
      'multiplechoice',
      options: ['<img src="A.png">', '<img src="a.png">'],
      correct: '<img src="A.png">',
    );
    expect(earned(q, '<img src="a.png">'), 0);
  });

  test('unsupported question types do not award invented marks', () {
    expect(earned(question('unknown', correct: 'x'), 'x'), 0);
  });
  test('multiple choice ignores case and markup, not content', () {
    final q = question(
      'multiplechoice',
      options: ['<p>Carbon Dioxide</p>', '<p>Oxygen</p>'],
      correct: '<p>Carbon Dioxide</p>',
    );
    expect(earned(q, '<p>Carbon Dioxide</p>'), 1);
    expect(earned(q, '<p>Oxygen</p>'), 0);
    expect(earned(q, null), 0);
  });

  test('multiple choice with picture options compares the pictures', () {
    final q = question(
      'multiplechoice',
      options: ['<img src="a.png">', '<img src="b.png">'],
      correct: '<img src="b.png">',
    );
    expect(earned(q, '<img src="a.png">'), 0);
    expect(earned(q, '<img src="b.png">'), 1);
  });

  test('multiple choice accepts an answer stored without its letter', () {
    final q = question(
      'multiplechoice',
      options: ['A. LCD', 'D.   CPU'],
      correct: 'CPU',
    );
    expect(earned(q, 'D.   CPU'), 1);
    expect(earned(q, 'A. LCD'), 0);
  });

  test('an answer key whose letter disagrees with its text uses the text', () {
    // Question 36 on the platform: the key says "B." with option A's words.
    final q = question(
      'multiplechoice',
      options: ['A.\tThank you very much.', 'B. \tOf course I deserve this.'],
      correct: 'B. \tThank you very much.',
    );
    expect(earned(q, 'A.\tThank you very much.'), 1);
    expect(earned(q, 'B. \tOf course I deserve this.'), 0);
  });

  test('true or false', () {
    final q = question('trueorfalse', correct: 'true');
    expect(earned(q, 'True'), 1);
    expect(earned(q, 'False'), 0);
  });

  test('short answer accepts every published answer regardless of case', () {
    final q = question(
      'shortanswer',
      correct: jsonEncode(['heart', 'cardiac muscle']),
    );
    expect(earned(q, 'HEART'), 1);
    expect(earned(q, ' cardiac   muscle '), 1);
    expect(earned(q, 'lung'), 0);
    expect(review(q, 'lung').correct, 'heart / cardiac muscle');
  });

  test('drag and drop scores each piece in its matching region', () {
    final q = Question.fromRow({
      'question_id': 2,
      'question_text': 'Arrange these parts',
      'question_type': 'draganddrop',
      'correct_answer': null,
      'selections': jsonEncode({
        'canvasW': 200,
        'canvasH': 100,
        'rects': [
          {'x': 0, 'y': 0, 'width': 40, 'height': 30},
          {'x': 60, 'y': 0, 'width': 40, 'height': 30},
        ],
      }),
    });
    expect(markAnswer(q, {0: 0, 1: 0}).earned, 1);
    expect(markAnswer(q, {0: 0, 1: 1}).earned, 2);
    expect(markAnswer(q, {0: 1, 1: 0}).earned, 0);
    expect(markAnswer(q, {}).outOf, 2);
  });

  test(
    'drag and drop layout accepts legacy region lists and negative sizes',
    () {
      final layout = DragDropLayout.parse(
        jsonEncode([
          {'x': 80, 'y': 50, 'width': -30, 'height': -20},
        ]),
      );
      expect(layout.regions.single.x, 50);
      expect(layout.regions.single.y, 30);
      expect(layout.regions.single.width, 30);
      expect(layout.regions.single.height, 20);
    },
  );

  test('checklist earns a mark per correct option', () {
    final q = question(
      'checklist',
      options: ['a', 'b', 'c'],
      correct: jsonEncode(['a', 'c']),
    );
    expect(earned(q, {'a', 'b'}), 0);
    expect(earned(q, {'a', 'b', 'c'}), 1);
    expect(earned(q, {'a', 'c'}), 2);
    expect(markAnswer(q, null).outOf, 2);
  });

  test('fill in the blanks earns a mark per blank', () {
    final q = question(
      'fillintheblanksnew',
      words: [
        {'word': 'Plants', 'id': 1},
        {'word': 'need', 'id': 2},
        {'word': 'water.', 'id': 3},
      ],
      answers: [
        {
          'content': {'word': 'Plants', 'id': 1},
          'id': 0,
        },
        {
          'content': {'word': 'water.', 'id': 3},
          'id': 1,
        },
      ],
    );
    expect(earned(q, {1: 'plants', 3: 'water'}), 2);
    expect(earned(q, {3: 'air'}), 0);
    expect(markAnswer(q, null).outOf, 2);
    expect(review(q, {1: 'x'}).answer, 'x, —');
  });

  test('a question without a published answer is not counted', () {
    expect(markAnswer(question('shortanswer'), 'x').outOf, 0);
  });

  test('typed answers cannot inject markup into the results', () {
    final q = question('shortanswer', correct: 'water');
    expect(review(q, '<b>x</b>').answer, isNot(contains('<b>')));
  });
}
