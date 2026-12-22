import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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

const _wrong = Color(0xFFD32F2F);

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
        _looks = null;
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
          unawaited(_groupPieces(pieces, generation));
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
        unawaited(_groupPieces(pieces, generation));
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
    // Pieces that look the same (three cut-outs of "TRUE") are the same
    // answer. Swap the dropped one for this space's own piece, wherever that
    // is: nothing visible changes, and marking by space stays fair.
    if (piece != region && _alike(piece, region)) {
      next.updateAll(
        (_, value) => value == piece
            ? region
            : value == region
            ? piece
            : value,
      );
    }
    setState(() {
      _placements = next;
      _checked = false;
    });
    widget.onChanged?.call(Map.of(next));
  }

  void _returnWrongPieces() {
    final next = Map<int, int>.of(_placements)
      ..removeWhere((region, piece) => !_fits(piece, region));
    setState(() {
      _placements = next;
      _checked = false;
    });
    widget.onChanged?.call(Map.of(next));
  }

  /// Which pieces show the same thing, by group; null until worked out.
  List<int>? _looks;

  bool _alike(int a, int b) {
    final looks = _looks;
    return looks != null &&
        a < looks.length &&
        b < looks.length &&
        looks[a] == looks[b];
  }

  Future<void> _groupPieces(List<Uint8List?> pieces, int generation) async {
    final prints = <PieceFingerprint?>[];
    for (final bytes in pieces) {
      prints.add(bytes == null ? null : await pieceFingerprint(bytes));
    }
    if (!mounted || generation != _loadGeneration) return;
    _looks = groupAlike(prints);
    // Pieces placed before this was worked out, or saved earlier: give each
    // space showing its own answer its own piece, so marking by space agrees.
    final tidy = _placements.map(
      (region, piece) =>
          MapEntry(region, _fits(piece, region) ? region : piece),
    );
    if (tidy.values.toSet().length == tidy.length &&
        !mapEquals(tidy, _placements)) {
      setState(() => _placements = tidy);
      widget.onChanged?.call(Map.of(tidy));
    }
  }

  /// The piece shows this space's answer: it is the space's own piece, or
  /// looks just like it.
  bool _fits(int piece, int region) => piece == region || _alike(piece, region);

  int get _correctCount => _placements.entries
      .where((entry) => _fits(entry.value, entry.key))
      .length;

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
                              // After Check answers: is this space right?
                              final verdict = _checked && piece != null
                                  ? _fits(piece, index)
                                  : null;
                              final colour = candidates.isNotEmpty
                                  ? Brand.success
                                  : switch (verdict) {
                                      true => Brand.success,
                                      false => _wrong,
                                      null => const Color(0xFF1976D2),
                                    };
                              final space = AnimatedContainer(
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
                                    color: colour,
                                    width:
                                        candidates.isNotEmpty || verdict != null
                                        ? 3
                                        : 2,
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
                              if (verdict == null) return space;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(child: space),
                                  Positioned(
                                    right: -9,
                                    top: -9,
                                    child: _Badge(
                                      key: ValueKey(
                                        'dragdrop-${verdict ? 'right' : 'wrong'}-$index',
                                      ),
                                      right: verdict,
                                    ),
                                  ),
                                ],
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
            if (widget.showCheck && _checked && _correctCount < regions.length)
              OutlinedButton.icon(
                key: const ValueKey('dragdrop-retry'),
                onPressed: _returnWrongPieces,
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Try the wrong ones again'),
              ),
          ],
        ),
        if (widget.showCheck && _checked) ...[
          const SizedBox(height: 10),
          _Feedback(correct: _correctCount, total: regions.length),
        ],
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

class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.right});

  final bool right;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: right ? Brand.success : _wrong,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: Icon(
      right ? Icons.check : Icons.close,
      size: 13,
      color: Colors.white,
    ),
  );
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.correct, required this.total});

  final int correct;
  final int total;

  @override
  Widget build(BuildContext context) {
    final all = correct == total;
    final wrong = total - correct;
    return Container(
      key: const ValueKey('dragdrop-feedback'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: all ? const Color(0xFFE7F8F0) : const Color(0xFFFDECEA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: all ? Brand.success : _wrong),
      ),
      child: Row(
        children: [
          Icon(
            all ? Icons.check_circle : Icons.info_outline,
            color: all ? Brand.success : _wrong,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              all
                  ? 'All $total correct. Well done!'
                  : '$correct of $total correct. '
                        '$wrong ${wrong == 1 ? 'piece is' : 'pieces are'} in the '
                        'wrong place, marked with a red cross. Move '
                        '${wrong == 1 ? 'it' : 'them'} and check again.',
              style: TextStyle(
                color: all ? const Color(0xFF1B5E20) : const Color(0xFF8E1B1B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a piece shows: where its ink is, ignoring the white around it and the
/// box's edges, so pieces cut from different boxes can be compared, and its
/// average colour.
class PieceFingerprint {
  PieceFingerprint._(
    this._ink,
    this._width,
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.colour,
  );

  final List<bool> _ink;
  final int _width;
  final int left, top, right, bottom;

  /// Average red, green and blue of everything that isn't near-white.
  final (double, double, double) colour;

  int get inkWidth => right - left + 1;
  int get inkHeight => bottom - top + 1;
  double get shape => inkWidth / inkHeight;

  /// Ink at a point given as a fraction of the ink's box.
  bool at(double x, double y) =>
      _ink[(top + (y * inkHeight).floor().clamp(0, inkHeight - 1)) * _width +
          left +
          (x * inkWidth).floor().clamp(0, inkWidth - 1)];
}

Future<PieceFingerprint?> pieceFingerprint(Uint8List png) async {
  try {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width, height = image.height;
    image.dispose();
    codec.dispose();
    if (data == null) return null;
    final ink = List<bool>.filled(width * height, false);
    var red = 0.0, green = 0.0, blue = 0.0, coloured = 0;
    // Skip a thin band at the edges, where table lines get caught.
    final edgeX = (width * .06).ceil(), edgeY = (height * .08).ceil();
    var left = width, top = height, right = -1, bottom = -1;
    for (var y = edgeY; y < height - edgeY; y++) {
      for (var x = edgeX; x < width - edgeX; x++) {
        final i = (y * width + x) * 4;
        if (data.getUint8(i + 3) < 64) continue;
        final r = data.getUint8(i), g = data.getUint8(i + 1);
        final b = data.getUint8(i + 2);
        if (r + g + b < 3 * 235) {
          red += r;
          green += g;
          blue += b;
          coloured++;
        }
        if ((r * 3 + g * 6 + b) ~/ 10 >= 128) continue;
        ink[y * width + x] = true;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right < 0) return null; // blank: nothing to compare
    return PieceFingerprint._(ink, width, left, top, right, bottom, (
      red / coloured,
      green / coloured,
      blue / coloured,
    ));
  } on Object {
    return null;
  }
}

/// True when two pieces show the same thing, such as three cut-outs of
/// "TRUE". Strict on purpose: matching two different answers would mark a
/// wrong answer right, while missing a match only keeps the usual marking.
/// They must have the same shape and colour and match cell for cell, allowing
/// a pixel's shift. Tuned on the published activities: the closest different
/// pieces ("Ca" and "Cu", or O and C atoms) always differ in some cell.
bool piecesLookAlike(PieceFingerprint a, PieceFingerprint b) {
  final ratio = a.shape / b.shape;
  if (ratio < .9 || ratio > 1 / .9) return false; // a long word and a short one
  final (ar, ag, ab) = a.colour;
  final (br, bg, bb) = b.colour;
  final colour = math.sqrt(
    (ar - br) * (ar - br) + (ag - bg) * (ag - bg) + (ab - bb) * (ab - bb),
  );
  if (colour > 60) return false; // a red H and a green H
  return _unmatchedCells(a, b, 24) == 0 && _unmatchedCells(a, b, 32) <= 5;
}

/// Cells with ink in one piece and none near it in the other, on a grid
/// [rows] high.
int _unmatchedCells(PieceFingerprint a, PieceFingerprint b, int rows) {
  final columns = math.max(6, (rows * (a.shape + b.shape) / 2).round());
  List<List<bool>> grid(PieceFingerprint f) => [
    for (var row = 0; row < rows; row++)
      [
        for (var column = 0; column < columns; column++)
          f.at((column + .5) / columns, (row + .5) / rows),
      ],
  ];
  final ga = grid(a), gb = grid(b);
  bool ink(List<List<bool>> g, int column, int row) =>
      column >= 0 &&
      column < columns &&
      row >= 0 &&
      row < rows &&
      g[row][column];
  bool unmatched(List<List<bool>> f, List<List<bool>> g, int column, int row) {
    if (!ink(f, column, row)) return false;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (ink(g, column + dx, row + dy)) return false;
      }
    }
    return true;
  }

  var count = 0;
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      if (unmatched(ga, gb, column, row) || unmatched(gb, ga, column, row)) {
        count++;
      }
    }
  }
  return count;
}

/// Puts pieces that look alike in the same group.
List<int> groupAlike(List<PieceFingerprint?> prints) {
  final groups = List<int>.generate(prints.length, (i) => i);
  for (var a = 0; a < prints.length; a++) {
    for (var b = 0; b < a; b++) {
      final pa = prints[a], pb = prints[b];
      if (pa != null && pb != null && piecesLookAlike(pa, pb)) {
        groups[a] = groups[b];
        break;
      }
    }
  }
  return groups;
}
