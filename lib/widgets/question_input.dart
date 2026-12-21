import 'package:flutter/material.dart';

import '/data/models.dart';
import '/theme.dart';
import 'content_html.dart';
import 'drag_drop_activity.dart';

/// The answer controls for one question. See `markAnswer` for what [answer]
/// holds for each type. Give it a key per question so text fields reset.
class QuestionInput extends StatelessWidget {
  const QuestionInput({
    super.key,
    required this.question,
    required this.answer,
    required this.onChanged,
  });

  final Question question;
  final Object? answer;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final currentAnswer = answer;
    switch (question.type) {
      case 'trueorfalse' || 'multiplechoice':
        final options = question.type == 'trueorfalse'
            ? const ['True', 'False']
            : question.options;
        return Column(
          children: [
            for (final option in options)
              _OptionTile(
                html: option,
                selected: answer == option,
                icon: answer == option
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                onTap: () => onChanged(option),
              ),
          ],
        );
      case 'checklist':
        final chosen = {...?(answer as Set<String>?)};
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Select ${question.correctOptions.length} correct options',
                style: TextStyle(color: Brand.muted),
              ),
            ),
            for (final option in question.options)
              _OptionTile(
                html: option,
                selected: chosen.contains(option),
                icon: chosen.contains(option)
                    ? Icons.check_box
                    : Icons.check_box_outline_blank,
                onTap: () => onChanged(
                  chosen.contains(option)
                      ? ({...chosen}..remove(option))
                      : chosen.length < question.correctOptions.length
                      ? {...chosen, option}
                      : chosen,
                ),
              ),
          ],
        );
      case 'draganddrop' || 'drag_and_drop' || 'dragdrop':
        return DragDropActivity(
          image: question.mainImage,
          selections: question.selections,
          images: question.images,
          initialPlacements: currentAnswer is Map
              ? {
                  for (final entry in currentAnswer.entries)
                    if (entry.key is int && entry.value is int)
                      entry.key as int: entry.value as int,
                }
              : const {},
          onChanged: onChanged,
        );
      case 'fillintheblanksnew':
        final typed = {...?(answer as Map<int, String>?)};
        return Wrap(
          spacing: 6,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final word in question.words)
              if (word.isBlank)
                SizedBox(
                  width: 170,
                  child: TextFormField(
                    initialValue: typed[word.id],
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Type here',
                    ),
                    onChanged: (text) {
                      typed[word.id] = text;
                      onChanged({...typed});
                    },
                  ),
                )
              else
                Text(word.word, style: const TextStyle(fontSize: 18)),
          ],
        );
      default:
        return TextFormField(
          initialValue: answer as String?,
          decoration: const InputDecoration(labelText: 'Your answer'),
          onChanged: onChanged,
        );
    }
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.html,
    required this.selected,
    required this.icon,
    required this.onTap,
  });

  final String html;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      selected: selected,
      child: Material(
        color: selected ? const Color(0xFFE8F2FC) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? Brand.blue : const Color(0xFFCBD5E1),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                Icon(icon, color: selected ? Brand.blue : Brand.muted),
                const SizedBox(width: 14),
                // The HTML widget takes taps for itself; let them through.
                Expanded(child: IgnorePointer(child: ContentHtml(html))),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
