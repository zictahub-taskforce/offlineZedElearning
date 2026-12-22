import 'dart:typed_data';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '/app_constants.dart';
import '/data/local_media.dart';
import '/data/models.dart';
import '/theme.dart';

/// Image cut-outs that can be dragged back into their matching regions.
class DragDropActivity extends StatefulWidget {
  const DragDropActivity({
    super.key,
    required this.image,
    required this.selections,
    this.images,
    this.initialPlacements = const {},
    this.onChanged,
    this.showCheck = false,
    this.defaultCanvasHeight = 600,
  });

  final String image;
  final Object? selections;
  final Object? images;
  final Map<int, int> initialPlacements;
  final ValueChanged<Map<int, int>>? onChanged;
  final bool showCheck;
  final double defaultCanvasHeight;

  @override
  State<DragDropActivity> createState() => _DragDropActivityState();
}

class _DragDropActivityState extends State<DragDropActivity> {
  late DragDropLayout _layout;
  int _loadGeneration = 0;
  late Map<int, int> _placements;
  List<Uint8List?> _pieces = const [];
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _layout = DragDropLayout.parse(
      widget.selections,
      defaultHeight: widget.defaultCanvasHeight,
    );
    _placements = Map.of(widget.initialPlacements);
    _preparePieces();
  }

  @override
  void didUpdateWidget(covariant DragDropActivity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selections != widget.selections ||
        oldWidget.image != widget.image ||
        oldWidget.images != widget.images ||
        oldWidget.defaultCanvasHeight != widget.defaultCanvasHeight) {
      _layout = DragDropLayout.parse(
        widget.selections,
        defaultHeight: widget.defaultCanvasHeight,
      );
      setState(() {
        _placements = Map.of(widget.initialPlacements);
        _checked = false;
        _pieces = const [];
      });
      _preparePieces();
    } else if (oldWidget.initialPlacements != widget.initialPlacements) {
      _placements = Map.of(widget.initialPlacements);
    }
  }

  String get _imageUrl {
    final raw = widget.image.trim();
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return '${FFAppConstants.mediaBaseUrl}${raw.replaceFirst(RegExp(r'^/storage/'), '').replaceFirst(RegExp(r'^/'), '')}';
  }

  Future<void> _preparePieces() async {
    final generation = ++_loadGeneration;
    var stored = widget.images;
    try {
      if (stored is String && !stored.trimLeft().startsWith('[')) {
        final saved = LocalMedia.find(stored);
        if (saved != null) stored = await saved.readAsString();
      }
      for (var i = 0; i < 2 && stored is String; i++) {
        stored = jsonDecode(stored);
      }
      if (stored is List &&
          stored.length == _layout.regions.length &&
          stored.isNotEmpty) {
        final pieces = <Uint8List>[];
        for (final item in stored) {
          final value = item as String;
          final local =
              !value.startsWith('data:') &&
                  RegExp(
                    r'\.(png|jpe?g|gif|webp)([?#].*)?$',
                    caseSensitive: false,
                  ).hasMatch(value)
              ? LocalMedia.find(value)
              : null;
          pieces.add(
            local != null
                ? await local.readAsBytes()
                : base64Decode(
                    value.startsWith('data:')
                        ? value.substring(value.indexOf(',') + 1)
                        : value,
                  ),
          );
        }
        if (mounted && generation == _loadGeneration) {
          setState(() => _pieces = pieces);
        }
        return;
      }
    } on Object {
      /* Legacy activities can regenerate pieces from the original. */
    }
    final file = LocalMedia.find(_imageUrl);
    if (file == null || _layout.regions.isEmpty) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _pieces = List.filled(_layout.regions.length, null));
      }
      return;
    }
    try {
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final frame = await codec.getNextFrame();
      final source = frame.image;
      final pieces = <Uint8List?>[];
      for (final region in _layout.regions) {
        final sx = region.x * source.width / _layout.canvasWidth;
        final sy = region.y * source.height / _layout.canvasHeight;
        final sw = region.width * source.width / _layout.canvasWidth;
        final sh = region.height * source.height / _layout.canvasHeight;
        final outWidth = sw.round().clamp(1, 1200);
        final outHeight = sh.round().clamp(1, 1200);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(
          source,
          Rect.fromLTWH(sx, sy, sw, sh),
          Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
          Paint(),
        );
        final picture = recorder.endRecording();
        final cropped = await picture.toImage(outWidth, outHeight);
        final bytes = await cropped.toByteData(format: ui.ImageByteFormat.png);
        pieces.add(bytes?.buffer.asUint8List());
        cropped.dispose();
        picture.dispose();
      }
      source.dispose();
      codec.dispose();
      if (mounted && generation == _loadGeneration) {
        setState(() => _pieces = pieces);
      }
    } on Object {
      if (mounted && generation == _loadGeneration) {
        setState(() => _pieces = List.filled(_layout.regions.length, null));
      }
    }
  }

  void _place(int region, int piece) {
    final next = Map<int, int>.of(_placements);
    next.removeWhere((_, value) => value == piece);
    next[region] = piece;
    setState(() {
      _placements = next;
      _checked = false;
    });
    widget.onChanged?.call(Map.of(next));
  }

  int get _correctCount =>
      _placements.entries.where((entry) => entry.key == entry.value).length;

  @override
  Widget build(BuildContext context) {
    final regions = _layout.regions;
    if (regions.isEmpty) {
      return const Text(
        'This drag-and-drop activity has no saved drop regions.',
        style: TextStyle(color: Brand.muted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Drag each piece into its matching space. '
          '${_placements.length} of ${regions.length} placed.',
          style: const TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: AspectRatio(
              aspectRatio: _layout.canvasWidth / _layout.canvasHeight,
              child: LayoutBuilder(
                builder: (context, constraints) => ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (widget.image.isNotEmpty)
                        Image(
                          image: _backgroundProvider(),
                          fit: BoxFit.fill,
                          errorBuilder: (_, _, _) => _emptyBoard(),
                        )
                      else
                        _emptyBoard(),
                      for (final (index, region) in regions.indexed)
                        Positioned(
                          left:
                              region.x /
                              _layout.canvasWidth *
                              constraints.maxWidth,
                          top:
                              region.y /
                              _layout.canvasHeight *
                              constraints.maxHeight,
                          width:
                              (region.width /
                                      _layout.canvasWidth *
                                      constraints.maxWidth)
                                  .clamp(32, constraints.maxWidth),
                          height:
                              (region.height /
                                      _layout.canvasHeight *
                                      constraints.maxHeight)
                                  .clamp(32, constraints.maxHeight),
                          child: DragTarget<int>(
                            onWillAcceptWithDetails: (_) => true,
                            onAcceptWithDetails: (details) =>
                                _place(index, details.data),
                            builder: (context, candidates, rejected) {
                              final piece = _placements[index];
                              return AnimatedContainer(
                                key: ValueKey('dragdrop-region-$index'),
                                duration: const Duration(milliseconds: 120),
                                alignment: Alignment.center,
                                // Solid, as on the website: the picture under
                                // a space shows its answer.
                                decoration: BoxDecoration(
                                  color: candidates.isNotEmpty
                                      ? const Color(0xFFE8F5E9)
                                      : Colors.white,
                                  border: Border.all(
                                    color: candidates.isNotEmpty
                                        ? Brand.success
                                        : const Color(0xFF1976D2),
                                    width: candidates.isNotEmpty ? 3 : 2,
                                  ),
                                ),
                                child: piece == null
                                    ? Align(
                                        alignment: Alignment.topLeft,
                                        child: Padding(
                                          padding: const EdgeInsets.all(3),
                                          child: Text(
                                            '${index + 1}',
                                            style: const TextStyle(
                                              color: Color(0xFF1976D2),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              height: 1,
                                            ),
                                          ),
                                        ),
                                      )
                                    : Draggable<int>(
                                        key: ValueKey(
                                          'dragdrop-placed-piece-$piece',
                                        ),
                                        data: piece,
                                        feedback: Material(
                                          elevation: 5,
                                          child: SizedBox(
                                            width: 112,
                                            height: 76,
                                            child: _pieceImage(piece),
                                          ),
                                        ),
                                        childWhenDragging: Opacity(
                                          opacity: .35,
                                          child: _pieceImage(
                                            piece,
                                            fit: BoxFit.fill,
                                          ),
                                        ),
                                        child: _pieceImage(
                                          piece,
                                          fit: BoxFit.fill,
                                        ),
                                      ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var piece = 0; piece < regions.length; piece++)
              if (!_placements.values.contains(piece))
                Draggable<int>(
                  key: ValueKey('dragdrop-piece-$piece'),
                  data: piece,
                  feedback: Material(
                    elevation: 5,
                    child: SizedBox(
                      width: 112,
                      height: 76,
                      child: _pieceImage(piece),
                    ),
                  ),
                  childWhenDragging: Opacity(
                    opacity: .3,
                    child: _pieceTile(piece),
                  ),
                  child: _pieceTile(piece),
                ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_placements.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _placements = {};
                    _checked = false;
                  });
                  widget.onChanged?.call(const <int, int>{});
                },
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Reset pieces'),
              ),
            if (widget.showCheck)
              FilledButton.icon(
                onPressed: _placements.length == regions.length
                    ? () => setState(() => _checked = true)
                    : null,
                icon: const Icon(Icons.check),
                label: const Text('Check answers'),
              ),
            if (widget.showCheck && _checked)
              Text(
                '$_correctCount of ${regions.length} correct',
                style: TextStyle(
                  color: _correctCount == regions.length
                      ? Brand.success
                      : Brand.amber,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ],
    );
  }

  ImageProvider _backgroundProvider() {
    final file = LocalMedia.find(_imageUrl);
    if (file != null) return FileImage(file);
    return const AssetImage('assets/images/error.png');
  }

  Widget _emptyBoard() => ColoredBox(
    color: const Color(0xFFEAF2F8),
    child: Center(
      child: Text(
        widget.image.isEmpty
            ? 'Activity image'
            : 'Picture not available offline',
        style: const TextStyle(color: Brand.muted),
      ),
    ),
  );

  Widget _pieceTile(int piece) => Container(
    width: 112,
    height: 76,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: Brand.line),
    ),
    child: _pieceImage(piece),
  );

  Widget _pieceImage(int piece, {BoxFit fit = BoxFit.contain}) {
    final bytes = piece < _pieces.length ? _pieces[piece] : null;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) =>
            const Center(child: Text('Picture unavailable')),
      );
    }
    return ColoredBox(
      color: const Color(0xFFE8F2FC),
      child: Center(
        child: Text(
          'Piece ${piece + 1}',
          style: const TextStyle(
            color: Brand.blue,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
