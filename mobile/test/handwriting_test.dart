import 'package:budong_tongxue/interaction/handwriting/handwriting_dock.dart';
import 'package:budong_tongxue/interaction/handwriting/handwriting_panel.dart';
import 'package:budong_tongxue/interaction/handwriting/ink_document.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('连续矢量笔迹使用固定画布坐标、颜色、粗细和压感', () {
    final paper = InkDocument()
      ..selectColor(const Color(0xff1669cf))
      ..selectWidth(9);
    addTearDown(paper.dispose);
    paper.start(const PointerDownEvent(
      pointer: 1,
      kind: PointerDeviceKind.stylus,
      position: Offset(25, 43),
      pressure: .3,
      pressureMin: 0,
      pressureMax: 1,
    ));
    for (var i = 0; i < 500; i++) {
      paper.move(PointerMoveEvent(
        pointer: 1,
        kind: PointerDeviceKind.stylus,
        position: Offset(26 + i * 1.5, 44),
        pressure: .75,
        pressureMin: 0,
        pressureMax: 1,
      ));
    }
    paper.end(const PointerUpEvent(
      pointer: 1,
      kind: PointerDeviceKind.stylus,
      position: Offset(810, 45),
    ));
    final line = paper.strokes.single;
    expect(line.points.length, 502);
    expect(line.points.first.position, const Offset(25, 43));
    expect(line.points.first.pressure, .3);
    expect(line.points.last.position, const Offset(810, 45));
    expect(line.points.last.pressure, .75);
    expect(line.width, 9);
    expect(line.color, const Color(0xff1669cf));
  });

  test('触控笔优先，画布取消误触，笔输入模式忽略普通触点', () {
    final paper = InkDocument();
    addTearDown(paper.dispose);
    paper.start(const PointerDownEvent(pointer: 1, position: Offset(100, 100)));
    paper.start(const PointerDownEvent(
        pointer: 2,
        kind: PointerDeviceKind.stylus,
        position: Offset(250, 360),
        timeStamp: Duration(seconds: 1)));
    paper.end(const PointerUpEvent(pointer: 1, position: Offset(100, 100)));
    paper.end(const PointerUpEvent(
        pointer: 2,
        kind: PointerDeviceKind.stylus,
        position: Offset(250, 360),
        timeStamp: Duration(milliseconds: 1050)));
    expect(paper.strokes.single.points.single.position, const Offset(250, 360));
    paper.setPenOnly(true);
    paper.start(const PointerDownEvent(
        pointer: 3,
        position: Offset(130, 200),
        timeStamp: Duration(seconds: 2)));
    paper.end(const PointerUpEvent(pointer: 3, position: Offset(130, 200)));
    expect(paper.strokes.length, 1);
    paper.setPenOnly(false);
    paper.start(const PointerDownEvent(
        pointer: 4,
        position: Offset(140, 200),
        timeStamp: Duration(seconds: 3)));
    paper.end(const PointerUpEvent(pointer: 4, position: Offset(150, 200)));
    expect(paper.strokes.length, 2);
    expect(paper.strokes.last.points.first.pressure, isNull);
  });

  test('跨越笔画的橡皮擦删除整笔，橡皮擦和清空都可撤销、恢复', () {
    final paper = InkDocument();
    addTearDown(paper.dispose);
    paper.start(const PointerDownEvent(pointer: 1, position: Offset(90, 140)));
    paper.end(const PointerUpEvent(pointer: 1, position: Offset(330, 140)));
    paper.start(const PointerDownEvent(pointer: 2, position: Offset(90, 440)));
    paper.end(const PointerUpEvent(pointer: 2, position: Offset(330, 440)));
    final before = paper.strokes;
    paper.selectTool(InkTool.eraser);
    paper.start(const PointerDownEvent(pointer: 3, position: Offset(220, 50)));
    paper.end(const PointerUpEvent(pointer: 3, position: Offset(220, 240)));
    expect(paper.strokes, [before.last]);
    paper.undo();
    expect(paper.strokes, before);
    paper.redo();
    expect(paper.strokes, [before.last]);
    paper.clear();
    expect(paper.strokes, isEmpty);
    paper.undo();
    expect(paper.strokes, [before.last]);
    paper.clear();
    expect(paper.canRedo, isFalse);
  });

  testWidgets('手机手写、拖高面板、平板分栏、全屏和返回保留同一笔迹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
    addTearDown(tester.view.reset);
    final state = AppState()..startSession();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(state: state, child: const MaterialApp(home: TeachPage())),
    );
    expect(find.byType(HandwritingPanel), findsNothing);
    await tester.tap(find.byTooltip('打开手写板'));
    await tester.pumpAndSettle();
    final bottom = find.byKey(const Key('handwriting-bottom-panel'));
    final canvas = find.byKey(const Key('handwriting-canvas'));
    final beforeHeight = tester.getSize(bottom).height;
    await tester.drag(find.text('手写教学板'), const Offset(0, -42));
    await tester.pumpAndSettle();
    expect(tester.getSize(bottom).height, greaterThan(beforeHeight));
    final phoneInk = await tester
        .startGesture(tester.getCenter(canvas) - const Offset(40, 20));
    await phoneInk.moveBy(const Offset(22, 7));
    await phoneInk.moveBy(const Offset(30, 30));
    await phoneInk.up();
    await tester.pump();
    final paper =
        tester.widget<HandwritingDock>(find.byType(HandwritingDock)).document;
    final phoneStroke = paper.strokes.single;
    expect(phoneStroke.points.length, greaterThan(1));

    tester.view.physicalSize = const Size(1300, 780);
    await tester.pumpAndSettle();
    expect(bottom, findsNothing);
    final split = find.byKey(const Key('handwriting-split-panel'));
    expect(split, findsOneWidget);
    expect(find.byKey(const Key('teaching-input')), findsOneWidget);
    final beforeWidth = tester.getSize(split).width;
    await tester.drag(find.byKey(const Key('handwriting-split-divider')),
        const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(split).width, greaterThan(beforeWidth));
    expect(identical(paper.strokes.first, phoneStroke), isTrue);

    await tester.tap(find.byTooltip('全屏书写'));
    await tester.pumpAndSettle();
    final stylus = await tester.startGesture(
      tester.getCenter(canvas),
      kind: PointerDeviceKind.stylus,
    );
    await stylus.moveBy(const Offset(90, -40));
    await stylus.up();
    await tester.pump();
    expect(paper.strokes.length, 2);
    await tester.tap(find.byTooltip('退出全屏'));
    await tester.pumpAndSettle();
    expect(paper.strokes.length, 2);
    await tester.tap(find.byTooltip('收起手写板'));
    await tester.pumpAndSettle();
    expect(find.byType(HandwritingPanel), findsNothing);
    await tester.tap(find.byTooltip('打开手写板'));
    await tester.pumpAndSettle();
    expect(paper.strokes.length, 2);

    final input = find.byKey(const Key('teaching-input'));
    await tester.enterText(input, '写完了，继续讲。');
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '写完了，继续讲。');
    await tester.tap(find.byTooltip('清空画布'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(paper.strokes.length, 2);
    await tester.tap(find.byTooltip('清空画布'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(paper.strokes, isEmpty);
    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(paper.strokes.length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('笔迹只重绘画布，手机软键盘占空间时暂收起手写区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    final paper = InkDocument();
    addTearDown(paper.dispose);
    var chatBuilds = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: HandwritingDock(
            document: paper,
            open: true,
            recording: false,
            keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
            onClose: () {},
            chat: Builder(builder: (context) {
              chatBuilds++;
              return const Text('对话');
            }),
          ),
        ),
      ),
    ));
    final canvas = find.byKey(const Key('handwriting-canvas'));
    final buildsBefore = chatBuilds;
    await tester.drag(canvas, const Offset(50, 10));
    await tester.pumpAndSettle();
    expect(paper.strokes, hasLength(1));
    expect(chatBuilds, buildsBefore);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(canvas, findsNothing);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(canvas, findsOneWidget);
    expect(paper.strokes, hasLength(1));
  });
}
