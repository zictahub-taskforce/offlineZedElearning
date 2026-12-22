import 'dart:convert';

import 'package:html/parser.dart' as html;

import 'models.dart';

/// Marks answers by the same rules as the web platform and mobile app: answers
/// are compared as plain text ignoring case, a fill-in-the-blank question earns
/// one mark per blank; checklist wrong selections cancel correct selections.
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
      final expected = q.blanks.map((b) => _blankKey(b.correct)).toList();
      var earned = 0;
      for (final blank in q.blanks) {
        final value = _blankKey(
          '${typed[blank.id] ?? typed['${blank.id}'] ?? ''}',
        );
        if (value.isEmpty) continue;
        if (q.blanksAnyOrder) {
          final index = expected.indexOf(value);
          if (index >= 0) {
            earned++;
            expected.removeAt(index);
          }
        } else if (value == _blankKey(blank.correct)) {
          earned++;
        }
      }
      return Mark(earned, q.blanks.length);
    case 'checklist':
      final correct = q.correctOptions
          .map((a) => _key(_correctOption(q, a)))
          .where((a) => a.isNotEmpty)
          .toSet();
      final chosen = answer is Iterable
          ? answer.map((a) => _key('$a')).toSet()
          : const <String>{};
      final hits = chosen.intersection(correct).length;
      return Mark(
        (hits - chosen.difference(correct).length).clamp(0, correct.length),
        correct.length,
      );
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
        if (_integer(placements[i] ?? placements['$i']) == i) earned++;
      }
      return Mark(earned, regions.length);
    case 'multiplechoice':
    case 'trueorfalse':
      final correct = q.correctAnswer;
      // A few questions were published without an answer and can't be marked.
      if (correct == null || _key(correct).isEmpty) return const Mark(0, 0);
      if (answer is! String || _key(answer).isEmpty) return const Mark(0, 1);
      final expected = q.type == 'multiplechoice'
          ? _correctOption(q, correct)
          : _truthKey(correct);
      return Mark(
        (q.type == 'trueorfalse' ? _truthKey(answer) : _key(answer)) ==
                _key(expected)
            ? 1
            : 0,
        1,
      );
    default:
      return const Mark(0, 0);
  }
}

bool isAnswered(Object? answer) => switch (answer) {
  String s => s.trim().isNotEmpty,
  Map m => m.values.any((v) => v != null && '$v'.trim().isNotEmpty),
  Iterable i => i.isNotEmpty,
  _ => false,
};

bool isQuestionAnswered(Question q, Object? answer) {
  if (q.type == 'fillintheblanksnew') {
    return answer is Map &&
        q.blanks.isNotEmpty &&
        q.blanks.every(
          (b) => '${answer[b.id] ?? answer['${b.id}'] ?? ''}'.trim().isNotEmpty,
        );
  }
  if (q.type == 'draganddrop') {
    final count = DragDropLayout.parse(q.selections).regions.length;
    final pieces = answer is Map
        ? List.generate(count, (i) => _integer(answer[i] ?? answer['$i']))
        : const <int?>[];
    return answer is Map &&
        count > 0 &&
        pieces.every((piece) => piece != null && piece >= 0 && piece < count) &&
        pieces.toSet().length == count;
  }
  return isAnswered(answer);
}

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
          .map((w) => escape.convert('${m[w.id] ?? m['${w.id}'] ?? ''}'.trim()))
          .map((t) => t.isEmpty ? '—' : t)
          .join(', '),
    Iterable i => i.join('<br>'),
    _ when q.type == 'shortanswer' => escape.convert('$answer'),
    _ => '$answer',
  };
}

String _describeCorrect(Question q) => switch (q.type) {
  'fillintheblanksnew' =>
    q.blanks.map((w) => const HtmlEscape().convert(w.correct)).join(', '),
  'checklist' => q.correctOptions.map((a) => _correctOption(q, a)).join('<br>'),
  'multiplechoice' => _correctOption(q, q.correctAnswer ?? ''),
  'trueorfalse' =>
    q.correctAnswer == null
        ? ''
        : _truthKey(q.correctAnswer!) == 'true'
        ? 'True'
        : 'False',
  'shortanswer' =>
    q.acceptedAnswers.map(const HtmlEscape().convert).join(' / '),
  'draganddrop' ||
  'drag_and_drop' ||
  'dragdrop' => 'Place each piece in the matching space.',
  _ => q.correctAnswer ?? '',
};

int? _integer(Object? value) => switch (value) {
  int i => i,
  num n when n.isFinite && n == n.roundToDouble() => n.toInt(),
  String s => int.tryParse(s),
  _ => null,
};

String _truthKey(String value) => switch (_key(value)) {
  't' || '1' || 'yes' => 'true',
  'f' || '0' || 'no' => 'false',
  final value => value,
};

/// A few stored answers drop the option's letter ("CPU" for "D. CPU").
String _correctOption(Question q, String correct) {
  final key = _key(correct);
  if (q.options.any((o) => _key(o) == key)) return correct;
  final lettered = RegExp(r'^[a-e]\s*[.)]\s*');
  for (final option in q.options) {
    if (_key(option).replaceFirst(lettered, '') == key) return option;
  }
  // The key's letter disagrees with its text ("B. <text of option A>"):
  // the text is the answer, the letter only a label.
  final text = key.replaceFirst(lettered, '');
  final byText = [
    for (final option in q.options)
      if (text.isNotEmpty && _key(option).replaceFirst(lettered, '') == text)
        option,
  ];
  if (byText.length == 1) return byText.single;
  final index =
      int.tryParse(key) ??
      (RegExp(r'^[a-z]$').hasMatch(key) ? key.codeUnitAt(0) - 97 : null);
  if (index != null && index >= 0 && index < q.options.length) {
    return q.options[index];
  }
  return correct;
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
  final text = body.text
      .split('')
      .map((c) => _superscripts[c] ?? c)
      .join()
      .replaceAll(RegExp(r'[\s ]+'), ' ')
      .trim()
      .toLowerCase();
  return '$text ${images.join(' ')}'.trim();
}

/// Blanks are cut from a sentence, so "water." must accept "water".
String _blankKey(String value) =>
    _key(value).replaceAll(RegExp(r'''^["'(“‘]+|[.,;:!?"')”’]+$'''), '');
