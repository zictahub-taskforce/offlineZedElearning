import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:url_launcher/url_launcher.dart';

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
    final cell = Style(
      padding: HtmlPaddings.symmetric(horizontal: 10, vertical: 6),
      border: Border.all(color: const Color(0xFFCBD5E1)),
      verticalAlign: VerticalAlign.middle,
    );
    return Html(
      data: data,
      style: {
        'body': Style(
          margin: Margins.zero,
          fontSize: FontSize(fontSize),
          lineHeight: const LineHeight(1.5),
          color: Brand.ink,
        ),
        'th': cell.copyWith(
          backgroundColor: Brand.page,
          fontWeight: FontWeight.w600,
        ),
        'td': cell,
      },
      onLinkTap: (url, _, _) {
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
        const TableHtmlExtension(),
      ],
    );
  }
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
