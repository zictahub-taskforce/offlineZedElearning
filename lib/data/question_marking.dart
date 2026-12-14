import 'dart:convert';

import 'package:html/parser.dart' as html;

import 'models.dart';

/// Marks answers by the same rules as the web platform and mobile app: answers
/// are compared as plain text ignoring case, a fill-in-the-blank question earns
/// one mark per blank, and a checklist one mark per correct option.
///
/// What the learner's answer looks like depends on the question type:
///  * multiplechoice, trueorfalse, shortanswer: a String
///  * checklist: a Set of the chosen options
///  * fillintheblanksnew: a Map of word id to the text typed
class Mark {
  const Mark(this.earned, this.outOf);

  final int earned;
  final int outOf;
}

Mark markAnswer(Question q, Object? answer) {
  switch (q.type) {
    case 'fillintheblanksnew':
      final typed = answer is Map ? answer : const {};
      return Mark(
        q.blanks
            .where(
              (b) => _blankKey('${typed[b.id] ?? ''}') == _blankKey(b.word),
            )
            .length,
        q.blanks.length,
      );
    case 'checklist':
      final correct = q.correctOptions.map(_key).toSet();
      final chosen = answer is Iterable
          ? answer.map((a) => _key('$a')).toSet()
          : const <String>{};
      return Mark(chosen.intersection(correct).length, correct.length);
    case 'shortanswer':
      final accepted = q.acceptedAnswers;
      if (accepted.isEmpty) return const Mark(0, 0);
      if (answer is! String || _key(answer).isEmpty) return const Mark(0, 1);
      return Mark(
        accepted.any((value) => _key(answer) == _key(value)) ? 1 : 0,
        1,
      );
    case 'draganddrop':
    case 'drag_and_drop':
    case 'dragdrop':
      final regions = DragDropLayout.parse(q.selections).regions;
      if (regions.isEmpty) return const Mark(0, 0);
      final placements = answer is Map ? answer : const {};
      var earned = 0;
      for (var i = 0; i < regions.length; i++) {
        if (_integer(placements[i]) == i) earned++;
      }
      return Mark(earned, regions.length);
    default:
      final correct = q.correctAnswer;
      // A few questions were published without an answer and can't be marked.
      if (correct == null || _key(correct).isEmpty) return const Mark(0, 0);
      if (answer is! String || _key(answer).isEmpty) return const Mark(0, 1);
      final expected = q.type == 'multiplechoice'
          ? _correctOption(q, correct)
          : correct;
      return Mark(_key(answer) == _key(expected) ? 1 : 0, 1);
  }
}

bool isAnswered(Object? answer) => switch (answer) {
  String s => s.trim().isNotEmpty,
  Map m => m.values.any((v) => '$v'.trim().isNotEmpty),
  Iterable i => i.isNotEmpty,
  _ => false,
};

MarkedAnswer review(Question q, Object? answer) {
  final mark = markAnswer(q, answer);
  return MarkedAnswer(
    question: q.text,
    answer: isAnswered(answer) ? _describe(q, answer!) : '',
    correct: _describeCorrect(q),
    earned: mark.earned,
    outOf: mark.outOf,
  );
}

/// The learner's answer as HTML. Anything they typed is escaped.
String _describe(Question q, Object answer) {
  const escape = HtmlEscape();
  return switch (answer) {
    Map m
        when q.type == 'draganddrop' ||
            q.type == 'drag_and_drop' ||
            q.type == 'dragdrop' =>
      m.entries
          .map((entry) {
            final region = _integer(entry.key);
            final piece = _integer(entry.value);
            if (region == null || piece == null) return '';
            return 'Region ${region + 1} <- Piece ${piece + 1}';
          })
          .where((line) => line.isNotEmpty)
          .join('<br>'),
    Map m =>
      q.blanks
          .map((w) => escape.convert('${m[w.id] ?? ''}'.trim()))
          .map((t) => t.isEmpty ? '—' : t)
          .join(', '),
    Iterable i => i.join('<br>'),
    _ when q.type == 'shortanswer' => escape.convert('$answer'),
    _ => '$answer',
  };
}

String _describeCorrect(Question q) => switch (q.type) {
  'fillintheblanksnew' => q.blanks.map((w) => w.word).join(', '),
  'checklist' => q.correctOptions.join('<br>'),
  'trueorfalse' => _key(q.correctAnswer ?? '') == 'true' ? 'True' : 'False',
  'shortanswer' =>
    q.acceptedAnswers.map(const HtmlEscape().convert).join(' / '),
  'draganddrop' ||
  'drag_and_drop' ||
  'dragdrop' => 'Place each piece in the matching space.',
  _ => q.correctAnswer ?? '',
};

int? _integer(Object? value) => switch (value) {
  int i => i,
  num n => n.toInt(),
  String s => int.tryParse(s),
  _ => null,
};

/// A few stored answers drop the option's letter ("CPU" for "D. CPU").
String _correctOption(Question q, String correct) {
  final key = _key(correct);
  if (q.options.any((o) => _key(o) == key)) return correct;
  final lettered = RegExp(r'^[a-e]\s*[.)]\s*');
  return q.options.firstWhere(
    (o) => _key(o).replaceFirst(lettered, '') == key,
    orElse: () => correct,
  );
}

const _superscripts = {
  '⁰': '0', '¹': '1', '²': '2', '³': '3', '⁴': '4', //
  '⁵': '5', '⁶': '6', '⁷': '7', '⁸': '8', '⁹': '9',
  '⁺': '+', '⁻': '-', '₀': '0', '₁': '1', '₂': '2',
  '₃': '3', '₄': '4', '₅': '5', '₆': '6', '₇': '7',
  '₈': '8', '₉': '9', '₊': '+', '₋': '-',
};

/// Comparable text. Options that are pictures compare by image address.
String _key(String value) {
  final body = html.parse(value).body;
  if (body == null) return '';
  final images = body
      .querySelectorAll('img')
      .map((i) => i.attributes['src'] ?? '');
  return '${body.text} ${images.join(' ')}'
      .split('')
      .map((c) => _superscripts[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[\s ]+'), ' ')
      .trim()
      .toLowerCase();
}

/// Blanks are cut from a sentence, so "water." must accept "water".
String _blankKey(String value) =>
    _key(value).replaceAll(RegExp(r'''^["'(“‘]+|[.,;:!?"')”’]+$'''), '');
