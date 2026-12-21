import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;
import 'package:flutter_html/flutter_html.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/labs.dart';

import '/data/local_media.dart';
import '/theme.dart';
import 'media_video.dart';

/// Renders HTML written in the content developer back office, keeping the
/// author's own colours and sizes. Images and videos come from the downloaded
/// copy when there is one.
class ContentHtml extends StatelessWidget {
  const ContentHtml(this.data, {super.key, this.fontSize = 17});

  final String data;

  /// For text the author didn't size.
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    // Office-authored lessons commonly include this valid CSS property, but
    // flutter_html parses `normal` as a font-feature tag (which must be four
    // characters). Drop that unsupported declaration before parsing.
    final safeData = _normalizeTables(data).replaceAll(
      RegExp(r'font-feature-settings\s*:\s*normal\s*;?', caseSensitive: false),
      '',
    );
    return Html(
      data: safeData,
      style: {
        'body': Style(
          margin: Margins.zero,
          fontSize: FontSize(fontSize),
          lineHeight: const LineHeight(1.5),
          color: Brand.ink,
        ),
        'div.offline-table-row': Style(
          padding: HtmlPaddings.symmetric(vertical: 6),
          border: Border(bottom: BorderSide(color: Color(0xFFCBD5E1))),
        ),
      },
      onLinkTap: (url, _, _) {
        final route = LabLibrary.offlineRoute(
          url ?? '',
          context.read<LabLibrary?>()?.labs ?? const [],
        );
        if (route != null) {
          context.push(route);
          return;
        }
        final uri = Uri.tryParse(url ?? '');
        if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
          launchUrl(uri);
        }
      },
      extensions: [
        TagExtension(
          tagsToExtend: {'img'},
          builder: (tag) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: MediaImage(
              tag.attributes['src'] ?? '',
              width: double.tryParse(tag.attributes['width'] ?? ''),
            ),
          ),
        ),
        TagExtension(
          tagsToExtend: {'video'},
          builder: (tag) => MediaVideo(
            tag.attributes['src'] ??
                tag.element?.querySelector('source')?.attributes['src'] ??
                '',
          ),
        ),
      ],
    );
  }
}

/// Office-authored tables often nest paragraphs and lists inside cells. The
/// table extension's grid layout overestimates these block children, so flatten
/// only those wrappers while preserving their text and inline formatting.
String _normalizeTables(String source) {
  final fragment = parseFragment(source);
  for (final paragraph in fragment.querySelectorAll('th p, td p').toList()) {
    _replaceTag(paragraph, 'span');
  }
  for (final item
      in fragment
          .querySelectorAll(
            'th > ul > li, th > ol > li, td > ul > li, td > ol > li',
          )
          .toList()) {
    _replaceTag(item, 'span');
  }
  for (final list
      in fragment
          .querySelectorAll('th > ul, th > ol, td > ul, td > ol')
          .toList()) {
    _replaceTag(list, 'span');
  }
  // The upstream table grid overflows on several valid office authored tables
  // with wide or merged cells. Stack each row with explicit separators so the
  // same content remains readable at any window width.
  for (final table in fragment.querySelectorAll('table').toList()) {
    final stacked = dom.Element.tag('div');
    for (final row in table.querySelectorAll('tr')) {
      final cells = row.children
          .where((cell) => cell.localName == 'th' || cell.localName == 'td')
          .toList();
      if (cells.isEmpty) continue;
      final line = dom.Element.tag('div')..classes.add('offline-table-row');
      for (var i = 0; i < cells.length; i++) {
        if (i > 0) line.append(dom.Text('  |  '));
        final content = dom.Element.tag('span')
          ..nodes.addAll(cells[i].nodes.toList());
        if (cells[i].localName == 'th') {
          line.append(dom.Element.tag('strong')..nodes.addAll(content.nodes));
        } else {
          line.append(content);
        }
      }
      stacked.append(line);
    }
    table.replaceWith(stacked);
  }
  return fragment.outerHtml;
}

void _replaceTag(dom.Element element, String tag) {
  final replacement = dom.Element.tag(tag)
    ..nodes.addAll(element.nodes.toList());
  element.replaceWith(replacement);
}

/// An image from the platform, the web, or embedded as a data URI. Click to
/// enlarge when [zoomable].
class MediaImage extends StatelessWidget {
  const MediaImage(this.src, {super.key, this.width, this.zoomable = true});

  final String src;
  final double? width;
  final bool zoomable;

  static Widget _missing(BuildContext _, Object _, StackTrace? _) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: Brand.page,
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.image_not_supported_outlined, size: 18, color: Brand.muted),
        SizedBox(width: 8),
        Flexible(
          child: Text(
            'Picture not available',
            style: TextStyle(fontSize: 13, color: Brand.muted),
          ),
        ),
      ],
    ),
  );

  ImageProvider? get _provider {
    if (src.startsWith('data:')) {
      try {
        return MemoryImage(
          base64Decode(
            src.substring(src.indexOf(',') + 1).replaceAll(RegExp(r'\s'), ''),
          ),
        );
      } on FormatException {
        return null;
      }
    }
    final file = LocalMedia.find(src);
    if (file != null) return FileImage(file);
    // Some content links to files on the author's own computer.
    return src.startsWith('http') ? NetworkImage(src) : null;
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null) return _missing(context, src, null);
    final image = Image(image: provider, width: width, errorBuilder: _missing);
    if (!zoomable) return image;
    return MouseRegion(
      cursor: SystemMouseCursors.zoomIn,
      child: GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            insetPadding: const EdgeInsets.all(32),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: Image(
                      image: provider,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: double.infinity,
                      errorBuilder: _missing,
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: IconButton.filledTonal(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        ),
        child: image,
      ),
    );
  }
}
