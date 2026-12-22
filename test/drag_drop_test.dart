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
}
