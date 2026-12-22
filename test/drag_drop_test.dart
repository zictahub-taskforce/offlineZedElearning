import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_platform_windows/widgets/drag_drop_activity.dart';

void main() {
  testWidgets('empty drop spaces hide the picture under them', (tester) async {
    // The picture of a finished activity has its answers where the spaces are.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DragDropActivity(
              image: 'uploads/answers.jpg',
              selections:
                  '[{"x":10,"y":10,"width":120,"height":40},'
                  '{"x":10,"y":80,"width":120,"height":40}]',
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (final index in [0, 1]) {
      final space = tester.widget<AnimatedContainer>(
        find.byKey(ValueKey('dragdrop-region-$index')),
      );
      final colour = (space.decoration! as BoxDecoration).color!;
      expect(colour.a, 1.0, reason: 'space ${index + 1} must be solid');
    }
  });

  testWidgets('checking shows which pieces are right and which are wrong', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<int, int>? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DragDropActivity(
              image: '',
              selections:
                  '[{"x":10,"y":10,"width":120,"height":40},'
                  '{"x":10,"y":80,"width":120,"height":40},'
                  '{"x":10,"y":150,"width":120,"height":40}]',
              showCheck: true,
              onChanged: (placed) => answer = placed,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    Future<void> drop(int piece, int region) async {
      final from = tester.getCenter(
        find.byKey(ValueKey('dragdrop-piece-$piece')),
      );
      await tester.dragFrom(
        from,
        tester.getCenter(find.byKey(ValueKey('dragdrop-region-$region'))) -
            from,
      );
      await tester.pumpAndSettle();
    }

    await drop(0, 0); // right
    await drop(1, 2); // wrong
    await drop(2, 1); // wrong
    await tester.tap(find.text('Check answers'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dragdrop-right-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('dragdrop-wrong-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('dragdrop-wrong-2')), findsOneWidget);
    expect(
      find.textContaining('1 of 3 correct. 2 pieces are in the wrong place'),
      findsOneWidget,
    );

    // Only the wrong ones go back, to try again.
    await tester.tap(find.byKey(const ValueKey('dragdrop-retry')));
    await tester.pumpAndSettle();
    expect(answer, {0: 0});
    expect(find.byKey(const ValueKey('dragdrop-wrong-1')), findsNothing);

    await drop(1, 1);
    await drop(2, 2);
    await tester.tap(find.text('Check answers'));
    await tester.pumpAndSettle();
    expect(find.text('All 3 correct. Well done!'), findsOneWidget);
    expect(find.byKey(const ValueKey('dragdrop-retry')), findsNothing);
  });
}
