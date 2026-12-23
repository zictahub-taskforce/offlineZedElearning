import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:school_platform_windows/data/local_media.dart';
import 'package:school_platform_windows/data/models.dart';
import 'package:school_platform_windows/widgets/drag_drop_activity.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PathProviderPlatform previous;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('activity-media');
    previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    final file = File(
      '${root.path}/media/uploads/practicalactivities/board.png',
    );
    file.createSync(recursive: true);
    file.writeAsBytesSync(File('assets/images/error.png').readAsBytesSync());
    file.copySync('${root.path}/media/uploads/main_image_legacy.png');
    await LocalMedia.initialize();
  });
  tearDown(() {
    PathProviderPlatform.instance = previous;
    root.deleteSync(recursive: true);
  });

  test('activity paths from both web storage disks resolve locally', () {
    for (final path in [
      'practicalactivities/board.png',
      '/uploads/practicalactivities/board.png',
      'https://elearningzambia.com/storage/uploads/practicalactivities/board.png',
      'https://old.example/uploads/practicalactivities/board.png',
    ]) {
      expect(LocalMedia.find(path), isNotNull, reason: path);
    }
    expect(LocalMedia.find('/storage/uploads/%2e%2e/private.png'), isNull);
    expect(LocalMedia.find('main_image_legacy.png'), isNotNull);
    expect(
      LocalMedia.find(
        'https://elearningzambia.com/storage/main_image_legacy.png',
      ),
      isNotNull,
    );
  });

  testWidgets('saved pieces can reference packaged image filenames', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DragDropActivity(
                image: 'main_image_legacy.png',
                images: jsonEncode(['main_image_legacy.png']),
                selections: const {
                  'canvasW': 600, 
                  'canvasH': 600,
                  'rects': [
                    {'x': 0, 'y': 0, 'width': 60, 'height': 60},
                  ],
                },
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<Image>(find.byType(Image))
          .where((image) => image.image is MemoryImage),
      isNotEmpty,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'authored pieces are displayed from packaged data without a download',
    (tester) async {
      final chip = base64Encode(
        File('assets/images/error.png').readAsBytesSync(),
      );
      final question = Question.fromRow({
        'question_id': 1,
        'question_type': 'draganddrop',
        'main_image': 'practicalactivities/board.png',
        'images': jsonEncode([chip]),
        'selections': jsonEncode({
          'canvasW': 600,
          'canvasH': 450,
          'rects': [
            {'x': 10, 'y': 10, 'width': 60, 'height': 60},
          ],
        }),
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DragDropActivity(
                image: question.mainImage,
                selections: question.selections,
                images: question.images,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('dragdrop-piece-0')), findsOneWidget);
      expect(
        tester
            .widgetList<Image>(find.byType(Image))
            .where((image) => image.image is MemoryImage),
        isNotEmpty,
      );
      expect(find.text('Piece 1'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
