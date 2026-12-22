import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '/data/error_log.dart';
import '/app_constants.dart';
import '/data/local_media.dart';
import '/data/models.dart';
import '/state/session.dart';
import '/theme.dart';
import '/widgets/common.dart';
import '/widgets/content_html.dart';
import '/widgets/drag_drop_activity.dart';
import '/widgets/media_video.dart';

class LessonScreen extends StatelessWidget {
  const LessonScreen(this.lessonId, {super.key});

  final int lessonId;

  @override
  Widget build(BuildContext context) => AsyncView<Lesson>(
    load: () => context.read<Session>().content.lesson(lessonId),
    builder: (context, lesson) => lesson.phases.isEmpty
        ? EmptyState(
            image: 'nothing_yet',
            title: 'This lesson has no content yet',
            action: OutlinedButton(
              onPressed: () => context.go('/subject/${lesson.syllabusId}'),
              child: Text('Back to ${lesson.subjectName}'),
            ),
          )
        : _LessonView(lesson),
  );
}

class _LessonView extends StatefulWidget {
  const _LessonView(this.lesson);

  final Lesson lesson;

  @override
  State<_LessonView> createState() => _LessonViewState();
}

class _LessonViewState extends State<_LessonView> {
  final _scroll = ScrollController();
  late int _index;

  Lesson get lesson => widget.lesson;

  @override
  void initState() {
    super.initState();
    final progress = context.read<Session>().lessonProgress(lesson.id);
    // Resume an unfinished lesson; start a finished one from the beginning.
    final resume = progress == null || progress.isComplete
        ? 0
        : lesson.phases.indexWhere((p) => p.id == progress.phaseId);
    _index = resume < 0 ? 0 : resume;
    WidgetsBinding.instance.addPostFrameCallback((_) => _record());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _record() {
    if (mounted) context.read<Session>().reachPhase(lesson, _index);
  }

  void _goTo(int index) {
    ErrorLog.screen('lesson ${lesson.id} part ${index + 1}');
    setState(() => _index = index);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _record();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final phase = lesson.phases[_index];
    return Column(
      children: [
        Expanded(
          child: PageBody(
            controller: _scroll,
            maxWidth: 900,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.go('/subject/${lesson.syllabusId}'),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(
                    '${lesson.subjectName} · ${lesson.topicName}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(lesson.name, style: text.displaySmall),
              const SizedBox(height: 20),
              _PhaseTabs(phases: lesson.phases, index: _index, onSelect: _goTo),
              const SizedBox(height: 16),
              _PhaseContent(phase, key: ValueKey(phase.id)),
            ],
          ),
        ),
        _bottomBar(),
      ],
    );
  }

  Widget _bottomBar() {
    final last = _index == lesson.phases.length - 1;
    final next = lesson.next;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Brand.line)),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Row(
            children: [
              if (_index > 0)
                OutlinedButton.icon(
                  onPressed: () => _goTo(_index - 1),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Back'),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (!last)
                      FilledButton(
                        onPressed: () => _goTo(_index + 1),
                        child: Text('Next: ${lesson.phases[_index + 1].name}'),
                      )
                    else ...[
                      if (next != null)
                        OutlinedButton(
                          onPressed: () => context.go('/lesson/${next.id}'),
                          child: const Text('Next lesson'),
                        ),
                      for (final a in lesson.assessments)
                        FilledButton.icon(
                          onPressed: () => context.go('/assessment/${a.id}'),
                          icon: const Icon(Icons.edit_note),
                          label: Text(
                            lesson.assessments.length == 1
                                ? 'Take the assessment'
                                : a.name,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhaseTabs extends StatelessWidget {
  const _PhaseTabs({
    required this.phases,
    required this.index,
    required this.onSelect,
  });

  final List<LessonPhase> phases;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (i, p) in phases.indexed)
        ChoiceChip(
          label: Text(p.name),
          selected: i == index,
          showCheckmark: false,
          onSelected: (_) => onSelect(i),
          selectedColor: Brand.blue,
          backgroundColor: Colors.white,
          side: BorderSide(color: i == index ? Brand.blue : Brand.line),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          labelStyle: TextStyle(
            fontFamily: 'Figtree',
            color: i == index ? Colors.white : Brand.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
    ],
  );
}

class _PhaseContent extends StatelessWidget {
  const _PhaseContent(this.phase, {super.key});

  final LessonPhase phase;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phase.tip.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 22),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFE7F8F0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_outline, color: Brand.success),
                const SizedBox(width: 12),
                Expanded(child: ContentHtml(phase.tip, fontSize: 16)),
              ],
            ),
          ),
        for (final (i, block) in phase.blocks.indexed) ...[
          if (i > 0) const SizedBox(height: 24),
          _Block(block),
        ],
      ],
    ),
  );
}

class _Block extends StatelessWidget {
  const _Block(this.block);

  final ContentBlock block;

  @override
  Widget build(BuildContext context) {
    if (block.hasPracticalActivity) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (block.html.isNotEmpty) ...[
              ContentHtml(block.html),
              const SizedBox(height: 16),
            ],
            if (block.practicalTip.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFE7F8F0),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ContentHtml(block.practicalTip),
              ),
              const SizedBox(height: 16),
            ],
            DragDropActivity(
              image: block.activityImage,
              selections: block.activitySelections,
              images: block.activityImages,
              showCheck: true,
              defaultCanvasHeight: 600,
            ),
          ],
        ),
      );
    }
    final text = block.html.isEmpty ? null : ContentHtml(block.html);
    if (!block.hasMedia) return text ?? const SizedBox.shrink();
    final media = Align(alignment: Alignment.centerLeft, child: _media());
    if (text == null) return media;

    return LayoutBuilder(
      builder: (context, box) {
        final beside =
            box.maxWidth >= 640 &&
            (block.textPosition == 'left' || block.textPosition == 'right');
        final textFirst =
            block.textPosition == 'top' || block.textPosition == 'left';
        final parts = textFirst ? [text, media] : [media, text];
        return beside
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: parts[0]),
                  const SizedBox(width: 24),
                  Expanded(child: parts[1]),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [parts[0], const SizedBox(height: 14), parts[1]],
              );
      },
    );
  }

  Widget _media() {
    final url = FFAppConstants.mediaBaseUrl + block.mediaUrl;
    if (block.isVideo) return MediaVideo(url);
    if (block.isImage) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520, maxWidth: 760),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: MediaImage(url),
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: () {
        final file = LocalMedia.find(url);
        launchUrl(file != null ? Uri.file(file.path) : Uri.parse(url));
      },
      icon: const Icon(Icons.description_outlined),
      label: const Text('Open document'),
    );
  }
}
