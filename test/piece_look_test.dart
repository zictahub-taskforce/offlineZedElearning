import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:school_platform_windows/widgets/drag_drop_activity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pieces of published activities that must, or must not, count as the same.
void main() {
  final path = File('assets/sqlite_db_files/sqlLiteElearning.db').absolute.path;
  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
  });
  tearDownAll(() => db.close());

  Future<List<PieceFingerprint?>> pieces(int textId) async {
    final rows = await db.query(
      'texts',
      columns: ['images'],
      where: 'text_id = ?',
      whereArgs: [textId],
    );
    final list = jsonDecode(rows.single['images']! as String) as List;
    return [
      for (final value in list.cast<String>())
        await pieceFingerprint(
          Uint8List.fromList(
            base64Decode(value.substring(value.indexOf(',') + 1)),
          ),
        ),
    ];
  }

  Future<bool> alike(int textId, int a, int b) async {
    final p = await pieces(textId);
    return piecesLookAlike(p[a]!, p[b]!);
  }

  testWidgets('pieces showing the same answer count as the same', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // Three cut-outs of TRUE and one of FALSE.
      expect(groupAlike(await pieces(5917)), [0, 0, 0, 3]);
      expect(await alike(6192, 1, 3), isTrue, reason: 'Yes and Yes');
      expect(await alike(5960, 0, 2), isTrue, reason: '1 and 1');
    });
  });

  testWidgets('pieces that differ in one small detail never match', (
    tester,
  ) async {
    await tester.runAsync(() async {
      expect(await alike(6273, 1, 6), isFalse, reason: 'Ca and Cu');
      expect(await alike(7825, 3, 6), isFalse, reason: '2- and 3-methyl');
      expect(await alike(7507, 1, 4), isFalse, reason: 'red H and green H');
      expect(await alike(7348, 0, 2), isFalse, reason: 'O and C atoms');
      expect(await alike(7588, 1, 2), isFalse, reason: 'CH3 and Si');
      expect(await alike(5917, 0, 3), isFalse, reason: 'TRUE and FALSE');
      expect(await alike(5987, 0, 1), isFalse, reason: 'Step 4 and Step 2');
      expect(await alike(5987, 2, 3), isFalse, reason: 'Step 3 and Step 5');
      expect(await alike(5790, 3, 5), isFalse, reason: 'Very hard and high');
    });
  });
}
