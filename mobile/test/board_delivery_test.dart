import 'dart:io';
import 'dart:typed_data';

import 'package:budong_tongxue/interaction/handwriting/board_draft_store.dart';
import 'package:budong_tongxue/interaction/handwriting/board_review.dart';
import 'package:budong_tongxue/interaction/handwriting/ink_document.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ink = {
    'version': 1,
    'width': 1000,
    'height': 680,
    'strokes': [
      {
        'color': 0xff151b23,
        'width': 5,
        'points': [
          [29, 48, null],
          [72, 63, .7]
        ],
      }
    ],
  };

  test('私有草稿串行写入、清理和账号隔离', () async {
    final dir = await Directory.systemTemp.createTemp('board-draft-test');
    addTearDown(() => dir.delete(recursive: true));
    Future<Directory> support() async => dir;
    final owner =
        BoardDraftStore('http://localhost', 1, 7, supportDirectory: support);
    final peer =
        BoardDraftStore('http://localhost', 2, 7, supportDirectory: support);
    await Future.wait([
      owner.save({'ink': ink}),
      owner.save({'ink': ink, 'as_teaching': true}),
    ]);
    expect((await owner.read())?['as_teaching'], true);
    expect((await owner.read())?['ink'], ink);
    expect(await peer.read(), isNull);
    await owner.save(null);
    expect(await owner.read(), isNull);
  });

  testWidgets('向量板书可生成真实 PNG 并以单独副本恢复', (tester) async {
    final source = InkDocument();
    final copy = InkDocument();
    addTearDown(source.dispose);
    addTearDown(copy.dispose);
    source.restore(ink);
    copy.restore(source.toJson());
    copy.clear();
    expect(source.strokes.single.points.last.pressure, .7);
    expect(copy.strokes, isEmpty);
    final image = await tester.runAsync(source.exportPng);
    expect(image!.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(image.length, greaterThan(90));
  });

  testWidgets('可渲染公式，人工修改后才确认并区分讲解和题设', (tester) async {
    final document = InkDocument();
    addTearDown(document.dispose);
    document
        .start(const PointerDownEvent(pointer: 1, position: Offset(30, 42)));
    document.end(const PointerUpEvent(pointer: 1, position: Offset(90, 65)));
    final image = await tester.runAsync<Uint8List>(document.exportPng);
    ReviewedBoard? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              result = await Navigator.push<ReviewedBoard>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BoardReview(
                      image: image!,
                      initial: const [
                        BoardBlock('latex', r'\frac{1}{2}'),
                        BoardBlock('uncertain', '分母模糊')
                      ],
                    ),
                  ));
            },
            child: const Text('打开核对'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开核对'));
    await tester.pumpAndSettle();
    expect(find.byType(Math), findsOneWidget);
    expect(find.textContaining('待核对的位置'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    await tester.enterText(find.byType(TextField).first, r'\frac{1}{3}');
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result?.blocks.first.content, r'\frac{1}{3}');
    expect(result?.asTeaching, isFalse);
  });
}
